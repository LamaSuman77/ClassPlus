// Firebase Admin SDK: Auth (verifies the app's ID tokens) and Firestore (all app data).
//
// Credentials, in order:
//  - FIRESTORE_EMULATOR_HOST / FIREBASE_AUTH_EMULATOR_HOST set: local emulators, no key needed.
//  - FIREBASE_SERVICE_ACCOUNT: path to the service-account key JSON (never commit it).
//  - GOOGLE_APPLICATION_CREDENTIALS: Google's standard variable, same kind of key file.
import fs from 'node:fs';
import path from 'node:path';
import { cert, getApps, initializeApp, type App } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore, Timestamp } from 'firebase-admin/firestore';
import { env } from '../config/env';
import type {
  AdminDoc,
  FavoriteQuestionDoc,
  ParticipantDoc,
  PresentationDoc,
  PulseDoc,
  ResponseDoc,
  SessionCodeDoc,
  SessionDoc,
  SlideDoc,
  StudentDoc,
  StudentSessionDoc,
  TeacherDoc,
} from './models';

export const usingEmulators = Boolean(env.FIRESTORE_EMULATOR_HOST);

function initFirebase(): App {
  const existing = getApps()[0];
  if (existing) return existing;
  if (usingEmulators) return initializeApp({ projectId: env.FIREBASE_PROJECT_ID });
  if (env.FIREBASE_SERVICE_ACCOUNT) {
    const keyPath = path.resolve(env.FIREBASE_SERVICE_ACCOUNT);
    if (!fs.existsSync(keyPath)) {
      throw new Error(`FIREBASE_SERVICE_ACCOUNT points to ${keyPath}, which does not exist`);
    }
    const key = JSON.parse(fs.readFileSync(keyPath, 'utf8')) as { project_id?: string };
    return initializeApp({ credential: cert(keyPath), projectId: key.project_id ?? env.FIREBASE_PROJECT_ID });
  }
  if (process.env.GOOGLE_APPLICATION_CREDENTIALS) return initializeApp({ projectId: env.FIREBASE_PROJECT_ID });
  throw new Error(
    'Firebase is not configured: set FIREBASE_SERVICE_ACCOUNT to your service-account key file, ' +
      'or FIRESTORE_EMULATOR_HOST and FIREBASE_AUTH_EMULATOR_HOST to use the local emulators (see README).',
  );
}

const app = initFirebase();

export const auth = getAuth(app);
export const db = getFirestore(app);
db.settings({ ignoreUndefinedProperties: true });

const typed = <T>(name: string) => db.collection(name) as FirebaseFirestore.CollectionReference<T>;

/** Top-level collections. Sub-collections hang off a session (see below). */
export const col = {
  admins: () => typed<AdminDoc>('admins'),
  teachers: () => typed<TeacherDoc>('teachers'),
  students: () => typed<StudentDoc>('students'),
  presentations: () => typed<PresentationDoc>('presentations'),
  slides: () => typed<SlideDoc>('slides'),
  sessions: () => typed<SessionDoc>('sessions'),
  /** One doc per code of a session that hasn't ended: makes codes unique among active sessions. */
  sessionCodes: () => typed<SessionCodeDoc>('sessionCodes'),
  /** Keyed by the SHA-256 hash of the participant token. */
  participants: () => typed<ParticipantDoc>('participants'),
};

/** sessions/{id}/responses/{slideId}_{participantId}: one answer per student per question. */
export const responsesOf = (sessionId: string) =>
  col.sessions().doc(sessionId).collection('responses') as FirebaseFirestore.CollectionReference<ResponseDoc>;

/** sessions/{id}/pulse/{round}_{participantId}: each student's pulse for one slide (see PulseDoc). */
export const pulseOf = (sessionId: string) =>
  col.sessions().doc(sessionId).collection('pulse') as FirebaseFirestore.CollectionReference<PulseDoc>;

/** students/{uid}/sessions/{sessionId}: sessions a logged-in student joined. */
export const studentSessionsOf = (studentId: string) =>
  col.students().doc(studentId).collection('sessions') as FirebaseFirestore.CollectionReference<StudentSessionDoc>;

/** students/{uid}/favorites/{slideId}: favorite class questions saved by a student. */
export const studentFavoritesOf = (studentId: string) =>
  col.students().doc(studentId).collection('favorites') as FirebaseFirestore.CollectionReference<FavoriteQuestionDoc>;

/** A new random document id (Firestore's auto-id format). */
export const newId = () => db.collection('_').doc().id;

export const now = () => Timestamp.now();

export function iso(t: Timestamp | null | undefined): string | null {
  return t ? t.toDate().toISOString() : null;
}

/** Deletes every doc of a query in batches (Firestore batches hold up to 500 writes). */
export async function deleteQuery(query: FirebaseFirestore.Query): Promise<void> {
  for (;;) {
    const snap = await query.limit(400).get();
    if (snap.empty) return;
    const batch = db.batch();
    for (const d of snap.docs) batch.delete(d.ref);
    await batch.commit();
    if (snap.size < 400) return;
  }
}
