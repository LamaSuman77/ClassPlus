import { Router } from 'express';
import { z } from 'zod';
import { AppError } from '../../lib/errors';
import { col, newId, now, studentSessionsOf } from '../../lib/firebase';
import { generateParticipantToken, hashToken } from '../../lib/tokens';
import { parse } from '../../lib/validate';
import { bearerToken, verifyFirebaseToken } from '../../middleware/auth';
import { joinLimiter } from '../../middleware/rateLimit';
import { realtime } from '../../realtime/registry';
import { findActiveSessionByCode } from './session.service';

const JoinBody = z.object({
  code: z.string().trim().regex(/^\d{6}$/, 'Enter the 6-digit code'),
  /** Optional: a token from an earlier join of the same session, to rejoin as the same participant. */
  participantToken: z.string().min(16).max(128).optional(),
});

const invalidCode = () => new AppError(404, 'SESSION_NOT_FOUND', 'This code is invalid or the session has ended');

export const joinRouter = Router();

joinRouter.post('/', joinLimiter, async (req, res) => {
  const { code, participantToken } = parse(JoinBody, req.body);
  const session = await findActiveSessionByCode(code);
  if (!session) throw invalidCode();

  // Optional student account link when the user is signed in as a student.
  let studentId: string | null = null;
  const bearer = bearerToken(req.headers.authorization);
  if (bearer) {
    const user = await verifyFirebaseToken(bearer);
    if (user && (await col.students().doc(user.uid).get()).exists) {
      studentId = user.uid;
    }
  }

  async function recordStudentSession(participantId: string) {
    if (!studentId) return;
    await studentSessionsOf(studentId).doc(session!.id).set({
      sessionId: session!.id,
      presentationTitle: session!.presentationTitle,
      code: session!.code,
      participantId,
      joinedAt: now(),
    }, { merge: true });
  }

  if (participantToken) {
    const tokenRef = col.participants().doc(hashToken(participantToken));
    const existing = (await tokenRef.get()).data();
    if (existing && existing.sessionId === session.id) {
      if (studentId && !existing.studentId) {
        await tokenRef.update({ studentId });
      }
      await recordStudentSession(existing.participantId);
      res.json({ participantToken, sessionId: session.id, rejoined: true });
      return;
    }
  }

  const token = generateParticipantToken();
  const participantId = newId();
  await col.participants().doc(hashToken(token)).create({
    sessionId: session.id,
    participantId,
    studentId,
    joinedAt: now(),
  });
  await recordStudentSession(participantId);
  realtime()?.participantJoined(session.id);
  res.status(201).json({ participantToken: token, sessionId: session.id, rejoined: false });
});
