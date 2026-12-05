import { Router } from 'express';
import type { UserRecord } from 'firebase-admin/auth';
import { destroyImage } from '../../lib/cloudinary';
import { AppError } from '../../lib/errors';
import { auth, col, db, deleteQuery, iso, now } from '../../lib/firebase';
import { logger } from '../../lib/logger';
import type { AdminDoc, TeacherDoc } from '../../lib/models';
import { parse } from '../../lib/validate';
import { adminIdOf, requireAdmin, requireMainAdmin } from '../../middleware/auth';
import { realtime } from '../../realtime/registry';
import { publicAdmin } from '../auth/auth.routes';
import { endSession } from '../sessions/session.service';
import { CreateAdminBody, CreateTeacherBody, UpdateTeacherBody } from './admin.schemas';

const UidParam = {
  safeParse(v: unknown) {
    if (typeof v === 'object' && v !== null && 'id' in v && typeof (v as { id: unknown }).id === 'string') {
      const id = (v as { id: string }).id.trim();
      if (id.length >= 1 && id.length <= 128 && !id.includes('/')) {
        return { success: true as const, data: { id } };
      }
    }
    return {
      success: false as const,
      error: { issues: [{ path: ['id'], message: 'Invalid id' }] },
    };
  },
};

function parseUid(params: unknown): string {
  const r = UidParam.safeParse(params);
  if (!r.success) throw AppError.badRequest('Invalid user id');
  return r.data.id;
}

async function listAllAuthUsers(): Promise<Map<string, UserRecord>> {
  const map = new Map<string, UserRecord>();
  let pageToken: string | undefined;
  do {
    const page = await auth.listUsers(1000, pageToken);
    for (const u of page.users) map.set(u.uid, u);
    pageToken = page.pageToken;
  } while (pageToken);
  return map;
}

function mapFirebaseAdminError(err: unknown): never {
  const code = (err as { code?: string })?.code ?? '';
  if (code === 'auth/email-already-exists') {
    throw new AppError(409, 'CONFLICT', 'An account with this email already exists', [
      { path: 'email', message: 'An account with this email already exists' },
    ]);
  }
  if (code === 'auth/invalid-email') {
    throw AppError.badRequest('Enter a valid email address', [{ path: 'email', message: 'Enter a valid email address' }]);
  }
  if (code === 'auth/invalid-password' || code === 'auth/weak-password') {
    throw AppError.badRequest('Password must be at least 8 characters', [
      { path: 'password', message: 'Use at least 8 characters' },
    ]);
  }
  if (code === 'auth/user-not-found') {
    throw AppError.notFound('Account not found');
  }
  throw err;
}

export const adminRouter = Router();
adminRouter.use(requireAdmin);

/** Overall system dashboard metrics + live/waiting sessions. */
adminRouter.get('/overview', async (_req, res) => {
  const [sessionsSnap, participantsSnap, teachersSnap, presentationsSnap, adminsSnap, authUsers] = await Promise.all([
    col.sessions().get(),
    col.participants().get(),
    col.teachers().get(),
    col.presentations().get(),
    col.admins().get(),
    listAllAuthUsers(),
  ]);

  const teacherById = new Map(teachersSnap.docs.map((d) => [d.id, d.data()]));
  const participantCountBySession = new Map<string, number>();
  for (const p of participantsSnap.docs) {
    const sid = p.data().sessionId;
    participantCountBySession.set(sid, (participantCountBySession.get(sid) ?? 0) + 1);
  }

  let waitingSessionsCount = 0;
  let liveSessionsCount = 0;
  let activeStudentsCount = 0;

  const runningSessions = sessionsSnap.docs
    .filter((d) => {
      const st = d.data().status;
      return st === 'WAITING' || st === 'LIVE';
    })
    .map((d) => {
      const s = d.data();
      if (s.status === 'WAITING') waitingSessionsCount++;
      if (s.status === 'LIVE') liveSessionsCount++;
      const count = participantCountBySession.get(d.id) ?? 0;
      activeStudentsCount += count;
      const teacher = teacherById.get(s.lecturerId);
      const slideIdx = s.slides.findIndex((sl) => sl.id === s.currentSlideId);
      return {
        id: d.id,
        code: s.code,
        presentationTitle: s.presentationTitle,
        status: s.status,
        lecturerId: s.lecturerId,
        lecturerName: teacher?.name ?? 'Unknown teacher',
        lecturerEmail: teacher?.email ?? '',
        participantsCount: count,
        currentSlideIndex: slideIdx >= 0 ? slideIdx : null,
        totalSlides: s.slides.length,
        startedAt: iso(s.startedAt),
      };
    })
    .sort((a, b) => (b.startedAt ?? '').localeCompare(a.startedAt ?? ''));

  const disabledAuthUsersCount = Array.from(authUsers.values()).filter((u) => u.disabled).length;

  res.json({
    runningSessionsCount: runningSessions.length,
    waitingSessionsCount,
    liveSessionsCount,
    totalSessionsCount: sessionsSnap.size,
    activeStudentsCount,
    totalStudentsCount: participantsSnap.size,
    teachersCount: teachersSnap.size,
    authUsersCount: authUsers.size,
    disabledAuthUsersCount,
    presentationsCount: presentationsSnap.size,
    adminsCount: adminsSnap.size,
    runningSessions,
  });
});

/** List every teacher profile along with login ID status and content counts. */
adminRouter.get('/teachers', async (_req, res) => {
  const [teachersSnap, presentationsSnap, sessionsSnap, authUsers] = await Promise.all([
    col.teachers().get(),
    col.presentations().get(),
    col.sessions().get(),
    listAllAuthUsers(),
  ]);

  const presCount = new Map<string, number>();
  for (const p of presentationsSnap.docs) {
    const lid = p.data().lecturerId;
    presCount.set(lid, (presCount.get(lid) ?? 0) + 1);
  }

  const activeSessionCount = new Map<string, number>();
  for (const s of sessionsSnap.docs) {
    const data = s.data();
    if (data.status === 'WAITING' || data.status === 'LIVE') {
      activeSessionCount.set(data.lecturerId, (activeSessionCount.get(data.lecturerId) ?? 0) + 1);
    }
  }

  const teachers = teachersSnap.docs
    .map((d) => {
      const t = d.data();
      const authUser = authUsers.get(d.id);
      return {
        id: d.id,
        name: t.name,
        email: t.email,
        avatarUrl: t.avatarUrl ?? null,
        presentationsCount: presCount.get(d.id) ?? 0,
        activeSessionsCount: activeSessionCount.get(d.id) ?? 0,
        disabled: authUser?.disabled ?? false,
        hasLoginId: Boolean(authUser),
        lastSignInAt: authUser?.metadata.lastSignInTime ?? null,
        createdAt: iso(t.createdAt),
      };
    })
    .sort((a, b) => (b.createdAt ?? '').localeCompare(a.createdAt ?? ''));

  res.json({ teachers, authUsersCount: authUsers.size });
});

/** Create a new teacher login ID + Firestore profile. */
adminRouter.post('/teachers', async (req, res) => {
  const body = parse(CreateTeacherBody, req.body);
  let user: UserRecord;
  try {
    user = await auth.createUser({
      email: body.email,
      password: body.password,
      displayName: body.name,
    });
  } catch (err) {
    mapFirebaseAdminError(err);
  }

  try {
    await auth.setCustomUserClaims(user.uid, { role: 'teacher' });
    const teacher: TeacherDoc = {
      name: body.name,
      email: body.email,
      role: 'teacher',
      avatarUrl: null,
      createdAt: now(),
    };
    await col.teachers().doc(user.uid).set(teacher);
    res.status(201).json({
      teacher: {
        id: user.uid,
        name: teacher.name,
        email: teacher.email,
        avatarUrl: null,
        presentationsCount: 0,
        activeSessionsCount: 0,
        disabled: false,
        hasLoginId: true,
        lastSignInAt: null,
        createdAt: iso(teacher.createdAt),
      },
    });
  } catch (err) {
    await auth.deleteUser(user.uid).catch(() => {});
    throw err;
  }
});

/** Edit / save / update a teacher's name, email, password, or disabled status. */
adminRouter.patch('/teachers/:id', async (req, res) => {
  const id = parseUid(req.params);
  const body = parse(UpdateTeacherBody, req.body);

  const ref = col.teachers().doc(id);
  const snap = await ref.get();
  if (!snap.exists) throw AppError.notFound('Teacher not found');
  const current = snap.data()!;

  try {
    const authPatch: { displayName?: string; email?: string; password?: string; disabled?: boolean } = {};
    if (body.name !== undefined) authPatch.displayName = body.name;
    if (body.email !== undefined) authPatch.email = body.email;
    if (body.password !== undefined) authPatch.password = body.password;
    if (body.disabled !== undefined) authPatch.disabled = body.disabled;
    if (Object.keys(authPatch).length > 0) {
      await auth.updateUser(id, authPatch);
    }
  } catch (err) {
    mapFirebaseAdminError(err);
  }

  const changes: Partial<TeacherDoc> = {
    ...(body.name !== undefined ? { name: body.name } : {}),
    ...(body.email !== undefined ? { email: body.email } : {}),
  };
  if (Object.keys(changes).length > 0) await ref.update(changes);

  const authUser = await auth.getUser(id).catch(() => null);
  res.json({
    teacher: {
      id,
      name: changes.name ?? current.name,
      email: changes.email ?? current.email,
      avatarUrl: current.avatarUrl ?? null,
      disabled: authUser?.disabled ?? body.disabled ?? false,
      hasLoginId: Boolean(authUser),
      lastSignInAt: authUser?.metadata.lastSignInTime ?? null,
      createdAt: iso(current.createdAt),
    },
  });
});

/** Delete a teacher, all their presentations/slides/sessions/images, and their Firebase Auth login. */
adminRouter.delete('/teachers/:id', async (req, res) => {
  const id = parseUid(req.params);
  if (id === adminIdOf(req)) throw AppError.badRequest('You cannot delete your own account here');

  const teacherRef = col.teachers().doc(id);
  const teacherSnap = await teacherRef.get();
  if (!teacherSnap.exists) throw AppError.notFound('Teacher not found');
  const teacher = teacherSnap.data()!;

  if ((await col.admins().doc(id).get()).exists) {
    throw AppError.badRequest('Remove admin role before deleting this account');
  }

  const [sessionsSnap, slidesSnap] = await Promise.all([
    col.sessions().where('lecturerId', '==', id).get(),
    col.slides().where('lecturerId', '==', id).get(),
  ]);

  for (const s of sessionsSnap.docs) {
    const data = s.data();
    if (data.status === 'WAITING' || data.status === 'LIVE') {
      await endSession(s.id);
      realtime()?.sessionEnded?.(s.id);
    }
    await deleteQuery(col.participants().where('sessionId', '==', s.id));
    await col.sessionCodes().doc(data.code).delete().catch(() => {});
    await db.recursiveDelete(s.ref);
  }

  const imageUrls: string[] = [];
  if (teacher.avatarUrl) imageUrls.push(teacher.avatarUrl);
  for (const sl of slidesSnap.docs) {
    const url = sl.data().imageUrl;
    if (url) imageUrls.push(url);
  }

  await deleteQuery(col.slides().where('lecturerId', '==', id));
  await deleteQuery(col.presentations().where('lecturerId', '==', id));
  await teacherRef.delete();

  try {
    await auth.deleteUser(id);
  } catch (err) {
    if ((err as { code?: string })?.code !== 'auth/user-not-found') {
      logger.warn({ err, id }, 'failed to delete Firebase Auth user for teacher');
    }
  }

  for (const url of imageUrls) void destroyImage(url);
  res.status(204).end();
});

/** Force-end a running session from the admin dashboard. */
adminRouter.post('/sessions/:id/end', async (req, res) => {
  const id = parseUid(req.params);
  const snap = await col.sessions().doc(id).get();
  if (!snap.exists) throw AppError.notFound('Session not found');
  await endSession(id);
  realtime()?.sessionEnded?.(id);
  res.json({ ok: true, sessionId: id });
});

/** List system admins (any admin can view; only main_admin can add/remove). */
adminRouter.get('/admins', async (_req, res) => {
  const snap = await col.admins().get();
  const admins = snap.docs
    .map((d) => publicAdmin(d.id, d.data()))
    .sort((a, b) => {
      if (a.isMainAdmin !== b.isMainAdmin) return a.isMainAdmin ? -1 : 1;
      return (a.createdAt ?? '').localeCompare(b.createdAt ?? '');
    });
  res.json({ admins });
});

/** Add another admin (Main Admin ONLY). Creates a Firebase user if needed or promotes an existing one. */
adminRouter.post('/admins', requireMainAdmin, async (req, res) => {
  const body = parse(CreateAdminBody, req.body);
  let user: UserRecord;
  try {
    user = await auth.getUserByEmail(body.email);
  } catch (err) {
    if ((err as { code?: string })?.code !== 'auth/user-not-found') {
      mapFirebaseAdminError(err);
    }
    if (!body.password) {
      throw AppError.badRequest('Password (at least 8 characters) is required for a new account', [
        { path: 'password', message: 'Enter at least 8 characters for this new admin' },
      ]);
    }
    try {
      user = await auth.createUser({
        email: body.email,
        password: body.password,
        displayName: body.name,
      });
    } catch (createErr) {
      mapFirebaseAdminError(createErr);
    }
  }

  const ref = col.admins().doc(user.uid);
  if ((await ref.get()).exists) {
    throw new AppError(409, 'CONFLICT', 'This user is already an admin');
  }

  const doc: AdminDoc = {
    name: body.name,
    email: body.email,
    role: 'admin',
    createdAt: now(),
    createdBy: adminIdOf(req),
  };
  await ref.set(doc);
  try {
    await auth.setCustomUserClaims(user.uid, { role: 'admin', isMainAdmin: false });
  } catch (err) {
    logger.warn({ err }, 'setting admin claim failed');
  }

  res.status(201).json({ admin: publicAdmin(user.uid, doc) });
});

/** Remove an admin (Main Admin ONLY; cannot remove main_admin or self). */
adminRouter.delete('/admins/:id', requireMainAdmin, async (req, res) => {
  const id = parseUid(req.params);
  if (id === adminIdOf(req)) throw AppError.badRequest('Main admin cannot remove themselves');

  const ref = col.admins().doc(id);
  const snap = await ref.get();
  if (!snap.exists) throw AppError.notFound('Admin not found');
  if (snap.data()!.role === 'main_admin') throw AppError.badRequest('Cannot remove the main admin');

  await ref.delete();
  const isTeacher = (await col.teachers().doc(id).get()).exists;
  await auth.setCustomUserClaims(id, isTeacher ? { role: 'teacher' } : {}).catch(() => {});
  res.status(204).end();
});

