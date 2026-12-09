import { AppError } from '../../lib/errors';
import { col, db, iso, now, pulseOf, responsesOf } from '../../lib/firebase';
import type { SessionDoc } from '../../lib/models';
import { generateSessionCode } from '../../lib/tokens';
import { slidesOf, type WithId } from '../presentations/presentation.service';

export type Audience = 'lecturer' | 'student';
export type LoadedSession = WithId<SessionDoc>;

export async function loadSession(sessionId: string): Promise<LoadedSession | null> {
  const snap = await col.sessions().doc(sessionId).get();
  const data = snap.data();
  return data ? { ...data, id: snap.id } : null;
}

export async function getOwnedSession(lecturerId: string, sessionId: string) {
  const session = await loadSession(sessionId);
  if (!session || session.lecturerId !== lecturerId) throw AppError.notFound('Session not found');
  return session;
}

/** The pulse round of the slide on screen ('waiting' before the first slide). See PulseDoc. */
export function pulseRound(session: Pick<SessionDoc, 'currentSlideId'>): string {
  return session.currentSlideId ?? 'waiting';
}

export function isRevealed(session: Pick<SessionDoc, 'revealedSlideIds'>, slideId: string): boolean {
  return (session.revealedSlideIds ?? []).includes(slideId);
}

/**
 * Shape sent in `session:state`. Students never receive `isCorrect`; once the lecturer reveals a
 * quiz answer they get `correctOptionId` for that slide only.
 */
export function buildState(session: LoadedSession, audience: Audience) {
  const slides = session.slides;
  const index = slides.findIndex((s) => s.id === session.currentSlideId);
  const slide = index >= 0 ? slides[index] : undefined;
  const revealed = slide ? isRevealed(session, slide.id) : false;
  const correctOptionId = slide?.options.find((o) => o.isCorrect)?.id;
  return {
    sessionId: session.id,
    status: session.status,
    showResultsToStudents: session.showResultsToStudents,
    totalSlides: slides.length,
    currentSlide: slide
      ? {
          id: slide.id,
          index,
          type: slide.type,
          question: slide.question,
          imageUrl: slide.imageUrl ?? null,
          options: slide.options.map((o) =>
            audience === 'lecturer' ? { id: o.id, label: o.label, isCorrect: o.isCorrect } : { id: o.id, label: o.label },
          ),
          revealed,
          ...(revealed && audience === 'student' && correctOptionId ? { correctOptionId } : {}),
        }
      : null,
    presentationTitle: session.presentationTitle,
    ...(audience === 'lecturer'
      ? { code: session.code, isFirstSlide: index === 0, isLastSlide: index === slides.length - 1 }
      : {}),
  };
}

export async function participantCount(sessionId: string): Promise<number> {
  const snap = await col.participants().where('sessionId', '==', sessionId).count().get();
  return snap.data().count;
}

/** Aggregated counts only; never which participant chose what. */
export async function resultsFor(session: LoadedSession, slideId: string) {
  const slide = session.slides.find((s) => s.id === slideId);
  const options = slide?.options ?? [];
  const [counts, participants] = await Promise.all([
    Promise.all(
      options.map(async (o) => {
        const snap = await responsesOf(session.id)
          .where('slideId', '==', slideId)
          .where('optionId', '==', o.id)
          .count()
          .get();
        return { optionId: o.id, count: snap.data().count };
      }),
    ),
    participantCount(session.id),
  ]);
  return { slideId, counts, answered: counts.reduce((a, c) => a + c.count, 0), participants };
}

/** Pulse totals for one round (one slide). Equality filters only, so no composite index is needed. */
export async function pulseFor(sessionId: string, round: string) {
  const [following, lost] = await Promise.all(
    (['FOLLOWING', 'LOST'] as const).map(async (state) => {
      const snap = await pulseOf(sessionId).where('round', '==', round).where('state', '==', state).count().get();
      return snap.data().count;
    }),
  );
  return { following: following!, lost: lost!, total: following! + lost! };
}

class CodeClash extends Error {}

/**
 * Creates a WAITING session with a code that is unique among sessions that haven't ended
 * (sessionCodes/{code} is claimed in the same transaction). Returns the presentation's active
 * session instead if there already is one.
 */
export async function createSession(lecturerId: string, presentationId: string) {
  for (let attempt = 0; attempt < 10; attempt++) {
    try {
      return await db.runTransaction(async (tx) => {
        const presRef = col.presentations().doc(presentationId);
        const presentation = (await tx.get(presRef)).data();
        if (!presentation || presentation.lecturerId !== lecturerId) throw AppError.notFound('Presentation not found');

        // Resume instead of creating a second active session for the same presentation.
        if (presentation.activeSessionId) {
          const active = (await tx.get(col.sessions().doc(presentation.activeSessionId))).data();
          if (active && active.status !== 'ENDED') {
            return { session: { id: presentation.activeSessionId, code: active.code, status: active.status }, resumed: true };
          }
        }

        const slides = await slidesOf(presentationId, tx);
        if (slides.length === 0) throw new AppError(400, 'NO_SLIDES', 'Add at least one slide before starting a session');

        const code = generateSessionCode();
        const codeRef = col.sessionCodes().doc(code);
        if ((await tx.get(codeRef)).exists) throw new CodeClash();

        const sessionRef = col.sessions().doc();
        const session: SessionDoc = {
          presentationId,
          lecturerId,
          presentationTitle: presentation.title,
          code,
          status: 'WAITING',
          currentSlideId: null,
          showResultsToStudents: false,
          slides: slides.map((s) => ({
            id: s.id,
            order: s.order,
            type: s.type,
            question: s.question,
            imageUrl: s.imageUrl ?? null,
            options: s.options,
          })),
          revealedSlideIds: [],
          startedAt: now(),
          endedAt: null,
        };
        tx.create(sessionRef, session);
        tx.create(codeRef, { sessionId: sessionRef.id });
        tx.update(presRef, { activeSessionId: sessionRef.id });
        return { session: { id: sessionRef.id, code, status: session.status }, resumed: false };
      });
    } catch (err) {
      if (err instanceof CodeClash) continue;
      throw err;
    }
  }
  throw new AppError(503, 'CODE_UNAVAILABLE', 'Could not allocate a session code, please retry');
}

/** Ends the session: frees its code and unlocks the presentation for editing. */
export async function endSession(sessionId: string) {
  await db.runTransaction(async (tx) => {
    const ref = col.sessions().doc(sessionId);
    const session = (await tx.get(ref)).data();
    if (!session || session.status === 'ENDED') return;
    const presRef = col.presentations().doc(session.presentationId);
    const presentation = (await tx.get(presRef)).data();
    const codeRef = col.sessionCodes().doc(session.code);
    const code = (await tx.get(codeRef)).data();

    tx.update(ref, { status: 'ENDED', endedAt: now() });
    if (code?.sessionId === sessionId) tx.delete(codeRef);
    if (presentation?.activeSessionId === sessionId) tx.update(presRef, { activeSessionId: null });
  });
}

/** The session behind a 6-digit code, if it hasn't ended. */
export async function findActiveSessionByCode(code: string): Promise<LoadedSession | null> {
  const entry = (await col.sessionCodes().doc(code).get()).data();
  if (!entry) return null;
  const session = await loadSession(entry.sessionId);
  return session && session.status !== 'ENDED' ? session : null;
}

export async function sessionSummary(session: LoadedSession) {
  const [responses, participants, pulses] = await Promise.all([
    responsesOf(session.id).get(),
    participantCount(session.id),
    pulseOf(session.id).get(),
  ]);
  const tally = new Map<string, number>();
  for (const d of responses.docs) {
    const { slideId, optionId } = d.data();
    const key = `${slideId}/${optionId}`;
    tally.set(key, (tally.get(key) ?? 0) + 1);
  }
  const pct = (n: number, d: number) => (d === 0 ? 0 : Math.round((n / d) * 1000) / 10);

  // Pulse per round (slide), so the summary shows where the class got lost.
  const pulseByRound = new Map<string, { following: number; lost: number; total: number }>();
  for (const d of pulses.docs) {
    const { round, state } = d.data();
    const t = pulseByRound.get(round) ?? { following: 0, lost: 0, total: 0 };
    if (state === 'FOLLOWING') t.following += 1;
    else t.lost += 1;
    t.total += 1;
    pulseByRound.set(round, t);
  }
  const pulseOfRound = (round: string) => pulseByRound.get(round) ?? { following: 0, lost: 0, total: 0 };

  const slides = session.slides.map((s) => {
    const options = s.options.map((o) => ({
      id: o.id,
      label: o.label,
      isCorrect: o.isCorrect,
      count: tally.get(`${s.id}/${o.id}`) ?? 0,
    }));
    const responseCount = options.reduce((a, o) => a + o.count, 0);
    const correct = options.filter((o) => o.isCorrect).reduce((a, o) => a + o.count, 0);
    return {
      slideId: s.id,
      index: s.order,
      type: s.type,
      question: s.question,
      responses: responseCount,
      options: options.map((o) => ({ ...o, percent: pct(o.count, responseCount) })),
      percentCorrect: s.type === 'QUIZ' ? pct(correct, responseCount) : null,
      pulse: pulseOfRound(s.id),
    };
  });

  return {
    sessionId: session.id,
    presentationId: session.presentationId,
    presentationTitle: session.presentationTitle,
    status: session.status,
    startedAt: iso(session.startedAt),
    endedAt: iso(session.endedAt),
    participants,
    /** Pulse on the slide that was showing when the session ended. */
    pulse: pulseOfRound(pulseRound(session)),
    slides,
  };
}

/**
 * Teaching activity for the Insights tab: totals across all of the lecturer's sessions plus the
 * most recent ones. Equality filter only (no composite index); sorted in memory.
 */
export async function lecturerInsights(lecturerId: string, recentLimit = 10) {
  const snap = await col.sessions().where('lecturerId', '==', lecturerId).get();
  const sessions = snap.docs
    .map((d) => ({ ...d.data(), id: d.id }))
    .sort((a, b) => b.startedAt.toMillis() - a.startedAt.toMillis());

  const rows = await Promise.all(
    sessions.map(async (s) => {
      const [participants, responses] = await Promise.all([
        participantCount(s.id),
        responsesOf(s.id).count().get().then((c) => c.data().count),
      ]);
      return {
        sessionId: s.id,
        presentationTitle: s.presentationTitle,
        status: s.status,
        startedAt: iso(s.startedAt),
        endedAt: iso(s.endedAt),
        participants,
        responses,
      };
    }),
  );

  const totalParticipants = rows.reduce((a, r) => a + r.participants, 0);
  const totalResponses = rows.reduce((a, r) => a + r.responses, 0);

  const nowMs = Date.now();
  const summarizeWindow = (days: number) => {
    const cutoff = nowMs - days * 24 * 60 * 60 * 1000;
    const subset = rows.filter((r) => (r.startedAt ? Date.parse(r.startedAt) >= cutoff : false));
    return {
      sessions: subset.length,
      participants: subset.reduce((a, r) => a + r.participants, 0),
      responses: subset.reduce((a, r) => a + r.responses, 0),
    };
  };

  return {
    sessions: rows.length,
    participants: totalParticipants,
    responses: totalResponses,
    avgResponsesPerSession: rows.length === 0 ? 0 : Math.round(totalResponses / rows.length),
    weekly: summarizeWindow(7),
    monthly: summarizeWindow(30),
    recent: rows.slice(0, recentLimit),
    history: rows,
  };
}

/** Per-student answer review once a session has ended (or for historical sessions). */
export async function buildStudentSessionReview(session: LoadedSession, participantId: string) {
  const responsesSnap = await responsesOf(session.id).where('participantId', '==', participantId).get();
  const chosenBySlide = new Map<string, string>();
  for (const d of responsesSnap.docs) {
    const data = d.data();
    chosenBySlide.set(data.slideId, data.optionId);
  }

  let correct = 0;
  let totalQuiz = 0;
  let answered = 0;

  const questions = [...session.slides]
    .sort((a, b) => a.order - b.order)
    .map((slide) => {
      const selectedOptionId = chosenBySlide.get(slide.id) ?? null;
      if (selectedOptionId !== null) answered++;
      const correctOptionId = slide.type === 'QUIZ' ? (slide.options.find((o) => o.isCorrect)?.id ?? null) : null;
      if (slide.type === 'QUIZ') totalQuiz++;
      const isCorrect =
        slide.type === 'QUIZ' && selectedOptionId !== null && correctOptionId !== null
          ? selectedOptionId === correctOptionId
          : null;
      if (isCorrect === true) correct++;

      return {
        slideId: slide.id,
        order: slide.order,
        type: slide.type,
        question: slide.question,
        imageUrl: slide.imageUrl ?? null,
        options: slide.options.map((o) => ({ id: o.id, label: o.label, isCorrect: o.isCorrect })),
        selectedOptionId,
        correctOptionId,
        isCorrect,
      };
    });

  return {
    sessionId: session.id,
    presentationTitle: session.presentationTitle,
    code: session.code,
    status: session.status,
    startedAt: iso(session.startedAt),
    endedAt: iso(session.endedAt),
    score: {
      correct,
      totalQuiz,
      answered,
      totalSlides: questions.length,
    },
    questions,
  };
}
