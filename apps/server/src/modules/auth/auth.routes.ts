import { Router } from 'express';
import { destroyImage, verifyUploadedImage } from '../../lib/cloudinary';
import { AppError } from '../../lib/errors';
import { auth, col, db, iso, now } from '../../lib/firebase';
import { logger } from '../../lib/logger';
import type { AdminDoc, TeacherDoc } from '../../lib/models';
import { parse } from '../../lib/validate';
import { lecturerIdOf, requireFirebaseUser, requireLecturer, resolveAdmin } from '../../middleware/auth';
import { authLimiter } from '../../middleware/rateLimit';
import { RegisterBody, UpdateMeBody } from './auth.schemas';

export function publicLecturer(id: string, t: TeacherDoc) {
  return { id, name: t.name, email: t.email, avatarUrl: t.avatarUrl ?? null, createdAt: iso(t.createdAt) };
}

export function publicAdmin(id: string, a: AdminDoc) {
  return {
    id,
    name: a.name,
    email: a.email,
    role: a.role,
    isMainAdmin: a.role === 'main_admin',
    createdAt: iso(a.createdAt),
    createdBy: a.createdBy ?? null,
  };
}

export const authRouter = Router();

/** Returns the signed-in account's role (main_admin / admin / teacher / null) and profile. */
authRouter.get('/session', requireFirebaseUser, async (req, res) => {
  const user = req.firebaseUser!;
  const [admin, teacherSnap] = await Promise.all([resolveAdmin(user), col.teachers().doc(user.uid).get()]);
  const teacher = teacherSnap.exists ? publicLecturer(user.uid, teacherSnap.data()!) : null;
  if (admin) {
    return res.json({ role: admin.role, admin: publicAdmin(user.uid, admin), lecturer: teacher });
  }
  if (teacher) {
    return res.json({ role: 'teacher', admin: null, lecturer: teacher });
  }
  res.json({ role: null, admin: null, lecturer: null });
});

/**
 * Creates the teacher profile (teachers/{uid}) for the signed-in Firebase account and gives it
 * the `role: teacher` claim. Safe to call again: an existing profile is returned unchanged.
 */
authRouter.post('/register', authLimiter, requireFirebaseUser, async (req, res) => {
  const { name } = parse(RegisterBody, req.body);
  const user = req.firebaseUser!;
  if (!user.email) throw AppError.badRequest('This account has no email address');

  const ref = col.teachers().doc(user.uid);
  const { teacher, created } = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (snap.exists) return { teacher: snap.data()!, created: false };
    const teacher: TeacherDoc = {
      name,
      email: user.email!.toLowerCase(),
      role: 'teacher',
      avatarUrl: null,
      createdAt: now(),
    };
    tx.create(ref, teacher);
    return { teacher, created: true };
  });
  if (created) {
    try {
      await auth.setCustomUserClaims(user.uid, { role: 'teacher' });
    } catch (err) {
      // The profile is what the API checks; the claim is for Firestore rules and other clients.
      logger.warn({ err }, 'setting the teacher claim failed');
    }
  }
  res.status(created ? 201 : 200).json({ lecturer: publicLecturer(user.uid, teacher) });
});

authRouter.get('/me', requireLecturer, (req, res) => {
  res.json({ lecturer: publicLecturer(lecturerIdOf(req), req.teacher!) });
});

/** Update the lecturer's name and/or avatar (avatarUrl from a signed upload, or null to remove). */
authRouter.patch('/me', requireLecturer, async (req, res) => {
  const body = parse(UpdateMeBody, req.body);
  const id = lecturerIdOf(req);
  const current = req.teacher!;

  let avatarUrl = body.avatarUrl;
  if (avatarUrl && avatarUrl !== current.avatarUrl) avatarUrl = await verifyUploadedImage(avatarUrl, 'avatar', id);

  const changes: Partial<TeacherDoc> = {
    ...(body.name !== undefined ? { name: body.name } : {}),
    ...(avatarUrl !== undefined ? { avatarUrl } : {}),
  };
  await col.teachers().doc(id).update(changes);
  if (avatarUrl !== undefined && current.avatarUrl && current.avatarUrl !== avatarUrl) void destroyImage(current.avatarUrl);
  res.json({ lecturer: publicLecturer(id, { ...current, ...changes }) });
});
