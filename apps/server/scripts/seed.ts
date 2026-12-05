/**
 * Seed: demo teacher (Firebase Auth account + teachers/{uid} profile) and the
 * "POP Lecture 4: Loops" presentation. Re-running replaces the seeded presentation.
 *
 *   npm run db:seed            (uses the same Firebase settings as the server: .env)
 */
import { auth, col, db, newId, now } from '../src/lib/firebase';
import type { AdminDoc, SlideDoc, SlideType, TeacherDoc } from '../src/lib/models';

const DEMO_EMAIL = 'demo@classpluse.app';
const DEMO_PASSWORD = 'Password123!';
const DEMO_NAME = 'Demo Lecturer';
const MAIN_ADMIN_EMAIL = process.env.MAIN_ADMIN_EMAIL?.trim().toLowerCase() || 'admin@classpluse.app';
const MAIN_ADMIN_PASSWORD = 'Admin123!';
const MAIN_ADMIN_NAME = 'Main Admin';
const PRESENTATION_TITLE = 'POP Lecture 4: Loops';

const slides: Array<{ type: SlideType; question: string; options: Array<{ label: string; isCorrect?: boolean }> }> = [
  {
    type: 'POLL',
    question: 'Is a string a primitive type?',
    options: [{ label: 'Yes' }, { label: 'No' }, { label: 'Depends on the language' }],
  },
  {
    type: 'QUIZ',
    question: 'Which loop always runs at least once?',
    options: [{ label: 'for' }, { label: 'while' }, { label: 'do-while', isCorrect: true }],
  },
];

async function ensureUser(email: string, password: string, displayName: string) {
  try {
    const user = await auth.getUserByEmail(email);
    await auth.updateUser(user.uid, { password, displayName });
    return user;
  } catch (err) {
    if ((err as { code?: string }).code !== 'auth/user-not-found') throw err;
    return auth.createUser({ email, password, displayName });
  }
}

async function seedMainAdmin() {
  const adminUser = await ensureUser(MAIN_ADMIN_EMAIL, MAIN_ADMIN_PASSWORD, MAIN_ADMIN_NAME);
  await auth.setCustomUserClaims(adminUser.uid, { role: 'admin', isMainAdmin: true });
  const ref = col.admins().doc(adminUser.uid);
  if (!(await ref.get()).exists) {
    const doc: AdminDoc = {
      name: MAIN_ADMIN_NAME,
      email: MAIN_ADMIN_EMAIL,
      role: 'main_admin',
      createdAt: now(),
      createdBy: null,
    };
    await ref.set(doc);
  }
  console.log(`Seeded main admin ${MAIN_ADMIN_EMAIL} / ${MAIN_ADMIN_PASSWORD}`);
}

async function main() {
  await seedMainAdmin();
  const user = await ensureUser(DEMO_EMAIL, DEMO_PASSWORD, DEMO_NAME);
  await auth.setCustomUserClaims(user.uid, { role: 'teacher' });
  const teacherRef = col.teachers().doc(user.uid);
  if (!(await teacherRef.get()).exists) {
    const teacher: TeacherDoc = { name: DEMO_NAME, email: DEMO_EMAIL, role: 'teacher', avatarUrl: null, createdAt: now() };
    await teacherRef.set(teacher);
  }

  // Replace an earlier seeded copy (only if no session is running on it).
  const old = await col.presentations().where('lecturerId', '==', user.uid).get();
  for (const p of old.docs) {
    if (p.data().title !== PRESENTATION_TITLE || p.data().activeSessionId) continue;
    const oldSlides = await col.slides().where('presentationId', '==', p.id).get();
    const batch = db.batch();
    for (const s of oldSlides.docs) batch.delete(s.ref);
    batch.delete(p.ref);
    await batch.commit();
  }

  const at = now();
  const presRef = col.presentations().doc();
  const batch = db.batch();
  batch.set(presRef, {
    lecturerId: user.uid,
    title: PRESENTATION_TITLE,
    slideCount: slides.length,
    activeSessionId: null,
    createdAt: at,
    updatedAt: at,
  });
  slides.forEach((s, i) => {
    const slide: SlideDoc = {
      presentationId: presRef.id,
      lecturerId: user.uid,
      order: i,
      type: s.type,
      question: s.question,
      imageUrl: null,
      options: s.options.map((o) => ({ id: newId(), label: o.label, isCorrect: o.isCorrect ?? false })),
      createdAt: at,
      updatedAt: at,
    };
    batch.set(col.slides().doc(), slide);
  });
  await batch.commit();

  console.log(`Seeded teacher ${DEMO_EMAIL} / ${DEMO_PASSWORD}`);
  console.log(`Seeded presentation "${PRESENTATION_TITLE}" with ${slides.length} slides`);
}

main()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error(err);
    process.exit(1);
  });
