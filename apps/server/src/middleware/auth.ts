import type { Request, RequestHandler } from 'express';
import type { DecodedIdToken } from 'firebase-admin/auth';
import { AppError } from '../lib/errors';
import { auth, col } from '../lib/firebase';
import { logger } from '../lib/logger';
import type { TeacherDoc } from '../lib/models';

declare global {
  // eslint-disable-next-line @typescript-eslint/no-namespace
  namespace Express {
    interface Request {
      firebaseUser?: DecodedIdToken;
      lecturerId?: string;
      teacher?: TeacherDoc;
    }
  }
}

export function bearerToken(header: string | undefined): string | null {
  if (!header) return null;
  const [scheme, token] = header.split(' ');
  return scheme?.toLowerCase() === 'bearer' && token ? token : null;
}

/** Verifies a Firebase ID token (signature, expiry, project). Null if it isn't valid. */
export async function verifyFirebaseToken(token: string): Promise<DecodedIdToken | null> {
  try {
    return await auth.verifyIdToken(token);
  } catch (err) {
    logger.debug({ err }, 'id token rejected');
    return null;
  }
}

/** Any signed-in Firebase user (used to create the teacher profile). */
export const requireFirebaseUser: RequestHandler = async (req, _res, next) => {
  const token = bearerToken(req.headers.authorization);
  const user = token ? await verifyFirebaseToken(token) : null;
  if (!user) throw AppError.unauthorized();
  req.firebaseUser = user;
  next();
};

/** A signed-in Firebase user who has a teacher profile. */
export const requireLecturer: RequestHandler = async (req, _res, next) => {
  const token = bearerToken(req.headers.authorization);
  const user = token ? await verifyFirebaseToken(token) : null;
  if (!user) throw AppError.unauthorized();
  const teacher = await col.teachers().doc(user.uid).get();
  if (!teacher.exists) throw new AppError(403, 'PROFILE_REQUIRED', 'Finish creating your teacher profile first');
  req.firebaseUser = user;
  req.lecturerId = user.uid;
  req.teacher = teacher.data();
  next();
};

export function lecturerIdOf(req: Request): string {
  if (!req.lecturerId) throw AppError.unauthorized();
  return req.lecturerId;
}
