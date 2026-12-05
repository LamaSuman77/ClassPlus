import type http from 'node:http';
import { Server, type Socket } from 'socket.io';
import type { DefaultEventsMap } from 'socket.io/dist/typed-events';
import { z } from 'zod';
import { env } from '../config/env';
import { corsOrigin } from '../app';
import { AppError } from '../lib/errors';
import { logger } from '../lib/logger';
import { FieldValue } from 'firebase-admin/firestore';
import { col, now, pulseOf, responsesOf } from '../lib/firebase';
import { DocId } from '../lib/validate';
import { verifyFirebaseToken } from '../middleware/auth';
import { hashToken } from '../lib/tokens';
import {
  buildState,
  endSession,
  isRevealed,
  loadSession,
  type LoadedSession,
  participantCount,
  pulseFor,
  pulseRound,
  resultsFor,
} from '../modules/sessions/session.service';
import { setRealtime } from './registry';
import { KeyedThrottle } from './throttle';

/** Payloads (validated with zod). */
const AnswerPayload = z.object({ slideId: DocId, optionId: DocId });
const PulsePayload = z.object({ state: z.enum(['FOLLOWING', 'LOST']) });
const GotoPayload = z.object({ slideId: DocId });
const TogglePayload = z.object({ show: z.boolean() });

type Ack = (res: { ok: true; [k: string]: unknown } | { ok: false; error: { code: string; message: string } }) => void;

interface SocketData {
  role: 'lecturer' | 'student';
  sessionId: string;
  lecturerId?: string;
  participantId?: string;
}

type AppSocket = Socket<DefaultEventsMap, DefaultEventsMap, DefaultEventsMap, SocketData>;

const room = (sessionId: string) => `session:${sessionId}`;
const lecturerRoom = (sessionId: string) => `session:${sessionId}:lecturer`;

/** Max events a single socket may send per second (spam-tap protection). */
const EVENTS_PER_SECOND = 10;

export function attachRealtime(server: http.Server) {
  const io = new Server(server, {
    cors: { origin: corsOrigin() },
    // Mobile clients reconnect on flaky Wi-Fi; keep detection reasonably quick.
    pingInterval: 10_000,
    pingTimeout: 8_000,
  });
  const throttle = new KeyedThrottle(env.BROADCAST_THROTTLE_MS);

  // ---------- broadcasts ----------

  async function broadcastState(sessionId: string) {
    const session = await loadSession(sessionId);
    if (!session) return;
    io.to(lecturerRoom(sessionId)).emit('session:state', buildState(session, 'lecturer'));
    io.to(room(sessionId)).except(lecturerRoom(sessionId)).emit('session:state', buildState(session, 'student'));
  }

  function scheduleCount(sessionId: string) {
    throttle.run(`count:${sessionId}`, async () => {
      io.to(room(sessionId)).emit('participants:count', { count: await participantCount(sessionId) });
    });
  }

  function scheduleResults(sessionId: string) {
    throttle.run(`results:${sessionId}`, async () => {
      const session = await loadSession(sessionId);
      if (!session?.currentSlideId) return;
      const results = await resultsFor(session, session.currentSlideId);
      // Students only receive results when the lecturer has switched them on.
      io.to(session.showResultsToStudents ? room(sessionId) : lecturerRoom(sessionId)).emit('results:update', results);
    });
  }

  function schedulePulse(sessionId: string) {
    throttle.run(`pulse:${sessionId}`, async () => {
      const session = await loadSession(sessionId);
      if (!session) return;
      // Pulse totals are for the lecturer only, and only for the slide on screen.
      io.to(lecturerRoom(sessionId)).emit('pulse:update', await pulseFor(sessionId, pulseRound(session)));
    });
  }

  function notifySessionEnded(sessionId: string) {
    io.to(room(sessionId)).emit('session:ended', { sessionId });
    void io
      .in(room(sessionId))
      .except(lecturerRoom(sessionId))
      .fetchSockets()
      .then((sockets) => {
        for (const s of sockets) s.disconnect(true);
      })
      .catch(() => {});
  }

  setRealtime({ participantJoined: scheduleCount, sessionEnded: notifySessionEnded });

  // ---------- authentication on connect ----------

  io.use(async (socket: AppSocket, next) => {
    try {
      const authData = (socket.handshake.auth ?? {}) as Record<string, unknown>;
      if (typeof authData.participantToken === 'string') {
        const participant = (await col.participants().doc(hashToken(authData.participantToken)).get()).data();
        if (!participant) return next(socketError('UNAUTHORIZED', 'Invalid participant token'));
        const session = await loadSession(participant.sessionId);
        if (!session) return next(socketError('UNAUTHORIZED', 'Invalid participant token'));
        if (session.status === 'ENDED') return next(socketError('SESSION_ENDED', 'This session has ended'));
        socket.data = { role: 'student', sessionId: participant.sessionId, participantId: participant.participantId };
        return next();
      }
      if (typeof authData.token === 'string' && typeof authData.sessionId === 'string') {
        const user = await verifyFirebaseToken(authData.token);
        if (!user) return next(socketError('UNAUTHORIZED', 'Invalid or expired token'));
        const lecturerId = user.uid;
        const parsedId = DocId.safeParse(authData.sessionId);
        const session = parsedId.success ? await loadSession(parsedId.data) : null;
        if (!session || session.lecturerId !== lecturerId) {
          return next(socketError('NOT_FOUND', 'Session not found'));
        }
        socket.data = { role: 'lecturer', sessionId: authData.sessionId, lecturerId };
        return next();
      }
      return next(socketError('UNAUTHORIZED', 'Missing credentials'));
    } catch (err) {
      logger.error({ err }, 'socket auth failed');
      return next(socketError('INTERNAL_ERROR', 'Could not authenticate'));
    }
  });

  // ---------- connection ----------

  io.on('connection', (socket: AppSocket) => {
    const { sessionId, role } = socket.data;

    // Handlers are registered synchronously (below) so events sent right after connecting, such as
    // a queued offline answer, are not lost; each handler waits for this setup to finish first.
    const ready = (async () => {
      await socket.join(room(sessionId));
      if (role === 'lecturer') await socket.join(lecturerRoom(sessionId));
      // Send the latest state on (re)connect.
      try {
        await sendSnapshot(socket);
      } catch (err) {
        logger.error({ err }, 'snapshot failed');
      }
    })();

    const allow = rateGate();
    const on = (event: string, roleRequired: SocketData['role'], handler: (payload: unknown) => Promise<object | void>) => {
      socket.on(event, async (payload: unknown, maybeAck?: unknown) => {
        const ack: Ack = typeof maybeAck === 'function' ? (maybeAck as Ack) : () => undefined;
        await ready;
        if (!allow()) return ack({ ok: false, error: { code: 'RATE_LIMITED', message: 'Slow down' } });
        if (socket.data.role !== roleRequired) {
          return ack({ ok: false, error: { code: 'FORBIDDEN', message: 'Not allowed for this role' } });
        }
        try {
          const result = await handler(payload);
          ack({ ok: true, ...(result ?? {}) });
        } catch (err) {
          ack({ ok: false, error: toSocketError(err) });
        }
      });
    };

    // ----- lecturer -----

    on('session:start', 'lecturer', async () => {
      const session = await requireSession(sessionId);
      if (session.status === 'ENDED') throw new AppError(409, 'SESSION_ENDED', 'This session has ended');
      if (session.status === 'WAITING') {
        const first = session.slides[0];
        if (!first) throw new AppError(400, 'NO_SLIDES', 'This presentation has no slides');
        await col.sessions().doc(sessionId).update({ status: 'LIVE', currentSlideId: first.id });
      }
      await broadcastState(sessionId);
      scheduleResults(sessionId);
      schedulePulse(sessionId); // the first slide starts a new pulse round
    });

    /** Shows another slide: new state for everyone, its results, and a fresh pulse round. */
    async function moveTo(slideId: string) {
      await col.sessions().doc(sessionId).update({ currentSlideId: slideId });
      await broadcastState(sessionId);
      scheduleResults(sessionId);
      schedulePulse(sessionId);
    }

    on('slide:next', 'lecturer', async () => {
      const session = await requireLive(sessionId);
      const slides = session.slides;
      const index = slides.findIndex((s) => s.id === session.currentSlideId);
      const next = slides[index + 1];
      if (!next) throw new AppError(409, 'NO_MORE_SLIDES', 'This is the last slide');
      await moveTo(next.id);
    });

    on('slide:prev', 'lecturer', async () => {
      const session = await requireLive(sessionId);
      const index = session.slides.findIndex((s) => s.id === session.currentSlideId);
      const previous = index > 0 ? session.slides[index - 1] : undefined;
      if (!previous) throw new AppError(409, 'NO_PREVIOUS_SLIDE', 'This is the first slide');
      await moveTo(previous.id);
    });

    on('slide:goto', 'lecturer', async (payload) => {
      const { slideId } = GotoPayload.parse(payload);
      const session = await requireLive(sessionId);
      if (!session.slides.some((s) => s.id === slideId)) {
        throw new AppError(404, 'NOT_FOUND', 'Slide not found in this session');
      }
      await moveTo(slideId);
    });

    /** Shows the correct answer of the current quiz slide to students and closes answering. */
    on('answer:reveal', 'lecturer', async () => {
      const session = await requireLive(sessionId);
      const slide = session.slides.find((s) => s.id === session.currentSlideId);
      if (!slide) throw new AppError(409, 'SESSION_NOT_LIVE', 'No question is showing');
      if (slide.type !== 'QUIZ') throw new AppError(400, 'NOT_A_QUIZ', 'Only quiz questions have a correct answer');
      if (!isRevealed(session, slide.id)) {
        await col.sessions().doc(sessionId).update({ revealedSlideIds: FieldValue.arrayUnion(slide.id) });
      }
      await broadcastState(sessionId);
      scheduleResults(sessionId);
      return { slideId: slide.id };
    });

    on('results:toggle', 'lecturer', async (payload) => {
      const { show } = TogglePayload.parse(payload);
      const session = await requireSession(sessionId);
      if (session.status === 'ENDED') throw new AppError(409, 'SESSION_ENDED', 'This session has ended');
      await col.sessions().doc(sessionId).update({ showResultsToStudents: show });
      await broadcastState(sessionId);
      scheduleResults(sessionId);
      return { show };
    });

    on('session:end', 'lecturer', async () => {
      await requireSession(sessionId);
      await endSession(sessionId);
      io.to(room(sessionId)).emit('session:ended', { sessionId });
      // Students are done; lecturers stay connected to read the summary if they want.
      const sockets = await io.in(room(sessionId)).except(lecturerRoom(sessionId)).fetchSockets();
      for (const s of sockets) s.disconnect(true);
    });

    // ----- student -----

    on('answer:submit', 'student', async (payload) => {
      const { slideId, optionId } = AnswerPayload.parse(payload);
      const session = await requireLive(sessionId);
      if (session.currentSlideId !== slideId) {
        throw new AppError(409, 'SLIDE_CLOSED', 'This question is closed');
      }
      if (isRevealed(session, slideId)) {
        throw new AppError(409, 'SLIDE_CLOSED', 'The answer has been revealed, so this question is closed');
      }
      const slide = session.slides.find((s) => s.id === slideId);
      if (!slide?.options.some((o) => o.id === optionId)) {
        throw new AppError(400, 'INVALID_OPTION', 'That option does not belong to this question');
      }
      const participantId = socket.data.participantId!;
      // One doc per student per question: a new answer replaces the old one.
      await responsesOf(sessionId).doc(`${slideId}_${participantId}`).set({ slideId, optionId, participantId, updatedAt: now() });
      scheduleResults(sessionId);
      return { slideId, optionId };
    });

    on('pulse:set', 'student', async (payload) => {
      const { state } = PulsePayload.parse(payload);
      const session = await requireSession(sessionId);
      if (session.status === 'ENDED') throw new AppError(409, 'SESSION_ENDED', 'This session has ended');
      const participantId = socket.data.participantId!;
      // One pulse per student per slide: the latest tap on the slide on screen counts.
      const round = pulseRound(session);
      await pulseOf(sessionId).doc(`${round}_${participantId}`).set({ round, participantId, state, updatedAt: now() });
      schedulePulse(sessionId);
      return { state, round };
    });
  });

  // ---------- helpers ----------

  async function sendSnapshot(socket: AppSocket) {
    const { sessionId, role, participantId } = socket.data;
    const session = await requireSession(sessionId);
    socket.emit('session:state', buildState(session, role));
    socket.emit('participants:count', { count: await participantCount(sessionId) });

    const canSeeResults = role === 'lecturer' || session.showResultsToStudents;
    if (session.currentSlideId && canSeeResults) {
      socket.emit('results:update', await resultsFor(session, session.currentSlideId));
    }
    if (role === 'lecturer') {
      socket.emit('pulse:update', await pulseFor(sessionId, pulseRound(session)));
    } else if (participantId) {
      // Let a reconnecting student restore their own selection and pulse.
      const [answerSnap, pulseSnap] = await Promise.all([
        session.currentSlideId ? responsesOf(sessionId).doc(`${session.currentSlideId}_${participantId}`).get() : null,
        pulseOf(sessionId).doc(`${pulseRound(session)}_${participantId}`).get(),
      ]);
      const answer = answerSnap?.data();
      socket.emit('me:state', {
        answer: answer ? { slideId: answer.slideId, optionId: answer.optionId } : null,
        pulse: pulseSnap.data()?.state ?? null,
      });
    }
  }

  return {
    io,
    async close() {
      throttle.clear();
      setRealtime(null);
      await new Promise<void>((resolve) => io.close(() => resolve()));
    },
  };
}

async function requireSession(sessionId: string): Promise<LoadedSession> {
  const session = await loadSession(sessionId);
  if (!session) throw AppError.notFound('Session not found');
  return session;
}

async function requireLive(sessionId: string) {
  const session = await requireSession(sessionId);
  if (session.status !== 'LIVE') {
    throw new AppError(409, session.status === 'ENDED' ? 'SESSION_ENDED' : 'SESSION_NOT_LIVE', `Session is ${session.status.toLowerCase()}`);
  }
  return session;
}

function rateGate() {
  let windowStart = Date.now();
  let count = 0;
  return () => {
    const now = Date.now();
    if (now - windowStart >= 1000) {
      windowStart = now;
      count = 0;
    }
    count += 1;
    return count <= EVENTS_PER_SECOND;
  };
}

function socketError(code: string, message: string) {
  const err = new Error(message) as Error & { data: { code: string } };
  err.data = { code };
  return err;
}

function toSocketError(err: unknown): { code: string; message: string } {
  if (err instanceof AppError) return { code: err.code, message: err.message };
  if (err instanceof z.ZodError) return { code: 'VALIDATION_ERROR', message: err.issues.map((i) => i.message).join('; ') };
  logger.error({ err }, 'socket handler failed');
  return { code: 'INTERNAL_ERROR', message: 'Something went wrong' };
}
