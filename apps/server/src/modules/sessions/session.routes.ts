import { Router } from 'express';
import { z } from 'zod';
import { AppError } from '../../lib/errors';
import { col, studentSessionsOf } from '../../lib/firebase';
import { hashToken } from '../../lib/tokens';
import { DocId, IdParam, parse } from '../../lib/validate';
import { bearerToken, lecturerIdOf, requireLecturer, verifyFirebaseToken } from '../../middleware/auth';
import {
  buildState,
  buildStudentSessionReview,
  createSession,
  getOwnedSession,
  lecturerInsights,
  loadSession,
  participantCount,
  sessionSummary,
} from './session.service';

const CreateSessionBody = z.object({ presentationId: DocId });

export const sessionsRouter = Router();

/**
 * Student answer review for an ended session. Accessible to ANY joined student (via
 * `x-participant-token` header, `participantToken` query, or a signed-in student Bearer token).
 */
sessionsRouter.get('/:id/review', async (req, res) => {
  const { id } = parse(IdParam, req.params);
  const session = await loadSession(id);
  if (!session) throw AppError.notFound('Session not found');
  if (session.status !== 'ENDED') {
    throw new AppError(409, 'SESSION_NOT_ENDED', 'Answers can be reviewed after the teacher ends the session');
  }

  let participantId: string | null = null;
  const ptHeader = req.headers['x-participant-token'];
  const ptQuery = req.query.participantToken;
  const rawPt = typeof ptHeader === 'string' ? ptHeader : typeof ptQuery === 'string' ? ptQuery : null;
  if (rawPt) {
    const p = (await col.participants().doc(hashToken(rawPt)).get()).data();
    if (p && p.sessionId === id) participantId = p.participantId;
  }

  if (!participantId) {
    const bearer = bearerToken(req.headers.authorization);
    const user = bearer ? await verifyFirebaseToken(bearer) : null;
    if (user) {
      const ss = (await studentSessionsOf(user.uid).doc(id).get()).data();
      if (ss) participantId = ss.participantId;
    }
  }

  if (!participantId) {
    throw new AppError(403, 'FORBIDDEN', 'Only students who joined this session can review its answers');
  }

  res.json(await buildStudentSessionReview(session, participantId));
});

sessionsRouter.use(requireLecturer);

/** Start a session from a presentation. Returns the existing one if it's still active. */
sessionsRouter.post('/', async (req, res) => {
  const { presentationId } = parse(CreateSessionBody, req.body);
  const { session, resumed } = await createSession(lecturerIdOf(req), presentationId);
  res.status(resumed ? 200 : 201).json({ sessionId: session.id, code: session.code, status: session.status, resumed });
});

/** Insights tab: totals across the lecturer's sessions and the most recent ones. */
sessionsRouter.get('/', async (req, res) => {
  res.json(await lecturerInsights(lecturerIdOf(req)));
});

/** Current state for the lecturer (used to restore the waiting room / dashboard). */
sessionsRouter.get('/:id', async (req, res) => {
  const { id } = parse(IdParam, req.params);
  const session = await getOwnedSession(lecturerIdOf(req), id);
  res.json({ ...buildState(session, 'lecturer'), participants: await participantCount(id) });
});

sessionsRouter.get('/:id/summary', async (req, res) => {
  const { id } = parse(IdParam, req.params);
  const session = await getOwnedSession(lecturerIdOf(req), id);
  res.json(await sessionSummary(session));
});
