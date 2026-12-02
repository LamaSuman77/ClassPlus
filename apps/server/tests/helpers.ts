import request from 'supertest';
import type { Express } from 'express';

// Captured before any test can stub global fetch (see mockCloudinary).
const realFetch: typeof fetch = globalThis.fetch.bind(globalThis);

const PROJECT = () => process.env.FIREBASE_PROJECT_ID!;
const firestoreHost = () => process.env.FIRESTORE_EMULATOR_HOST!;
const authHost = () => process.env.FIREBASE_AUTH_EMULATOR_HOST!;

/** Wipes Firestore and every Firebase Auth account in the emulators. */
export async function resetDb() {
  const urls = [
    `http://${firestoreHost()}/emulator/v1/projects/${PROJECT()}/databases/(default)/documents`,
    `http://${authHost()}/emulator/v1/projects/${PROJECT()}/accounts`,
  ];
  for (const url of urls) {
    for (let attempt = 1; ; attempt++) {
      try {
        const r = await realFetch(url, { method: 'DELETE' });
        if (!r.ok) throw new Error(`emulator reset failed: ${r.status}`);
        break;
      } catch (err) {
        // The emulator occasionally drops a kept-alive connection; a retry gets a fresh one.
        if (attempt >= 3) throw new Error(`emulator reset failed (are the emulators running?): ${String(err)}`);
      }
    }
  }
}

/** Signs up in the Auth emulator, like the app does with Firebase Auth. Returns the ID token. */
export async function firebaseSignUp(email: string, password = 'Password123!') {
  const res = await realFetch(`http://${authHost()}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=test-api-key`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  const body = (await res.json()) as { idToken?: string; localId?: string; error?: unknown };
  if (!res.ok || !body.idToken) throw new Error(`firebase sign-up failed: ${JSON.stringify(body)}`);
  return { idToken: body.idToken, uid: body.localId! };
}

/** Signs in to the Auth emulator; returns a fresh ID token. */
export async function firebaseSignIn(email: string, password = 'Password123!') {
  const res = await realFetch(
    `http://${authHost()}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=test-api-key`,
    {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ email, password, returnSecureToken: true }),
    },
  );
  const body = (await res.json()) as { idToken?: string };
  if (!res.ok || !body.idToken) throw new Error(`firebase sign-in failed: ${JSON.stringify(body)}`);
  return body.idToken;
}

let counter = 0;

/** A Firebase account with a teacher profile. `token` is its Firebase ID token. */
export async function registerLecturer(app: Express, overrides: Partial<{ name: string; email: string; password: string }> = {}) {
  counter += 1;
  const name = overrides.name ?? `Lecturer ${counter}`;
  const email = overrides.email ?? `lecturer${counter}-${Date.now()}@example.com`;
  const password = overrides.password ?? 'Password123!';
  const { idToken } = await firebaseSignUp(email, password);
  const res = await request(app).post('/api/v1/auth/register').set(auth(idToken)).send({ name });
  if (res.status !== 201) throw new Error(`register failed: ${res.status} ${JSON.stringify(res.body)}`);
  return { token: idToken, lecturer: res.body.lecturer as { id: string; email: string }, password };
}

export const auth = (token: string) => ({ Authorization: `Bearer ${token}` });

export const pollSlide = {
  type: 'POLL',
  question: 'Is a string a primitive type?',
  options: [{ label: 'Yes' }, { label: 'No' }, { label: 'Depends on the language' }],
};

export const quizSlide = {
  type: 'QUIZ',
  question: 'Which loop always runs at least once?',
  options: [{ label: 'for' }, { label: 'while' }, { label: 'do-while', isCorrect: true }],
};

/** A delivery URL in the test Cloudinary account (see setup-env.ts). */
export const cloudUrl = (publicId: string, ext = 'jpg') =>
  `https://res.cloudinary.com/test-cloud/image/upload/v1700000000/${publicId}.${ext}`;

export const slideImage = (lecturerId: string, name = 'pic') => cloudUrl(`classpluse/slides/${lecturerId}/${name}`);
export const avatarImage = (lecturerId: string, name = 'me') => cloudUrl(`classpluse/avatars/${lecturerId}/${name}`);

/**
 * Stubs fetch for the Cloudinary Admin API lookup and destroy calls.
 * `lookup` controls what the resource lookup answers.
 */
export function mockCloudinary(lookup: { status?: number; bytes?: number; format?: string } = {}) {
  return jest.spyOn(global, 'fetch').mockImplementation(async (input, init) => {
    const url = String(input);
    const marker = '/resources/image/upload/';
    if (url.includes(marker)) {
      if (lookup.status && lookup.status !== 200) return new Response('{}', { status: lookup.status });
      const publicId = decodeURIComponent(url.split(marker)[1]!);
      const format = lookup.format ?? 'jpg';
      return new Response(
        JSON.stringify({ public_id: publicId, format, bytes: lookup.bytes ?? 120_000, secure_url: cloudUrl(publicId, format) }),
        { status: 200, headers: { 'content-type': 'application/json' } },
      );
    }
    if (url.endsWith('/image/destroy')) return new Response('{"result":"ok"}', { status: 200 });
    // Anything else (e.g. the Firebase emulators) goes through untouched.
    return realFetch(input, init);
  });
}
