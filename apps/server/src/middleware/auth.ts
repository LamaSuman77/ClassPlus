import type { Request, RequestHandler } from 'express';
import type { DecodedIdToken } from 'firebase-admin/auth';
import { env } from '../config/env';
import { AppError } from '../lib/errors';
import { auth, col, now } from '../lib/firebase';
import { logger } from '../lib/logger';
import type { AdminDoc, StudentDoc, TeacherDoc } from '../lib/models';

declare global {
  // eslint-disable-next-line @typescript-eslint/no-namespace
  namespace Express {
    interface Request {
      firebaseUser?: DecodedIdToken;
      lecturerId?: string;
      teacher?: TeacherDoc;
      studentId?: string;
      student?: StudentDoc;
      adminId?: string;
      admin?: AdminDoc;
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

/** Looks up `admins/{uid}` or bootstraps the configured MAIN_ADMIN_EMAIL on first sign-in. */
export async function resolveAdmin(user: DecodedIdToken): Promise<AdminDoc | null> {
  const ref = col.admins().doc(user.uid);
  const snap = await ref.get();
  if (snap.exists) return snap.data()!;
  const mainEmail = env.MAIN_ADMIN_EMAIL.trim().toLowerCase();
  if (mainEmail && user.email?.toLowerCase() === mainEmail) {
    const doc: AdminDoc = {
      name: (typeof user.name === 'string' && user.name.trim()) ? user.name.trim() : 'Main Admin',
      email: mainEmail,
      role: 'main_admin',
      createdAt: now(),
      createdBy: null,
    };
    await ref.set(doc);
    try {
      await auth.setCustomUserClaims(user.uid, { role: 'admin', isMainAdmin: true });
    } catch (err) {
      logger.warn({ err }, 'setting main_admin claim failed');
    }
    return doc;
  }
  return null;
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

/** A signed-in Firebase user who is an admin (either main_admin or admin). */
export const requireAdmin: RequestHandler = async (req, _res, next) => {
  const token = bearerToken(req.headers.authorization);
  const user = token ? await verifyFirebaseToken(token) : null;
  if (!user) throw AppError.unauthorized();
  const admin = await resolveAdmin(user);
  if (!admin) throw new AppError(403, 'ADMIN_REQUIRED', 'System admin access is required');
  req.firebaseUser = user;
  req.adminId = user.uid;
  req.admin = admin;
  next();
};

/** Restricted strictly to the Main Admin (the only role allowed to add or remove admins). */
export const requireMainAdmin: RequestHandler = async (req, res, next) => {
  await requireAdmin(req, res, (err) => {
    if (err) return next(err);
    if (req.admin?.role !== 'main_admin') {
      return next(new AppError(403, 'MAIN_ADMIN_REQUIRED', 'Only the main admin can add or manage admins'));
    }
    next();
  });
};

/** A signed-in Firebase user who has a student profile. */
export const requireStudent: RequestHandler = async (req, _res, next) => {
  const token = bearerToken(req.headers.authorization);
  const user = token ? await verifyFirebaseToken(token) : null;
  if (!user) throw AppError.unauthorized();
  const student = await col.students().doc(user.uid).get();
  if (!student.exists) throw new AppError(403, 'STUDENT_PROFILE_REQUIRED', 'Finish creating your student profile first');
  req.firebaseUser = user;
  req.studentId = user.uid;
  req.student = student.data();
  next();
};

export function lecturerIdOf(req: Request): string {
  if (!req.lecturerId) throw AppError.unauthorized();
  return req.lecturerId;
}

export function studentIdOf(req: Request): string {
  if (!req.studentId) throw AppError.unauthorized();
  return req.studentId;
}

export function adminIdOf(req: Request): string {
  if (!req.adminId) throw AppError.unauthorized();
  return req.adminId;
}
