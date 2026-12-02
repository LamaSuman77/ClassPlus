import request from 'supertest';
import { createApp } from '../src/app';
import { auth as adminAuth, col } from '../src/lib/firebase';
import { auth, firebaseSignIn, firebaseSignUp, registerLecturer, resetDb } from './helpers';

const app = createApp();

beforeEach(resetDb);

/** An unsigned token with the shape of a Firebase ID token for another project. */
function foreignToken(uid: string) {
  const enc = (o: object) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const t = Math.floor(Date.now() / 1000);
  return `${enc({ alg: 'none', typ: 'JWT' })}.${enc({
    iss: 'https://securetoken.google.com/some-other-project',
    aud: 'some-other-project',
    sub: uid,
    user_id: uid,
    iat: t,
    exp: t + 3600,
    auth_time: t,
  })}.`;
}

describe('POST /auth/register (teacher profile for a Firebase account)', () => {
  it('creates teachers/{uid} with the email from the token and the teacher claim', async () => {
    const { idToken, uid } = await firebaseSignUp('Ada@Example.com');
    const res = await request(app).post('/api/v1/auth/register').set(auth(idToken)).send({ name: '  Ada  ' });
    expect(res.status).toBe(201);
    expect(res.body.lecturer).toEqual({
      id: uid,
      name: 'Ada',
      email: 'ada@example.com',
      avatarUrl: null,
      createdAt: expect.any(String),
    });

    const doc = (await col.teachers().doc(uid).get()).data();
    expect(doc).toMatchObject({ name: 'Ada', email: 'ada@example.com', role: 'teacher' });
    expect((await adminAuth.getUser(uid)).customClaims).toEqual({ role: 'teacher' });
  });

  it('is idempotent: a second call returns the existing profile with 200', async () => {
    const { idToken } = await firebaseSignUp('twice@example.com');
    await request(app).post('/api/v1/auth/register').set(auth(idToken)).send({ name: 'First' }).expect(201);
    const again = await request(app).post('/api/v1/auth/register').set(auth(idToken)).send({ name: 'Second' });
    expect(again.status).toBe(200);
    expect(again.body.lecturer.name).toBe('First');
  });

  it('needs a Firebase token', async () => {
    const res = await request(app).post('/api/v1/auth/register').send({ name: 'Nobody' });
    expect(res.status).toBe(401);
  });

  it('validates the name', async () => {
    const { idToken } = await firebaseSignUp('noname@example.com');
    const res = await request(app).post('/api/v1/auth/register').set(auth(idToken)).send({ name: '   ' });
    expect(res.status).toBe(400);
    expect(res.body.error.code).toBe('VALIDATION_ERROR');
    expect(res.body.error.details.map((d: { path: string }) => d.path)).toEqual(['name']);
  });

  it('returns 400 INVALID_JSON for malformed JSON', async () => {
    const { idToken } = await firebaseSignUp('json@example.com');
    const res = await request(app)
      .post('/api/v1/auth/register')
      .set(auth(idToken))
      .set('Content-Type', 'application/json')
      .send('{"name":');
    expect(res.status).toBe(400);
    expect(res.body.error.code).toBe('INVALID_JSON');
  });
});

describe('GET /auth/me', () => {
  it('returns the current lecturer, also with a token from a later sign-in', async () => {
    const { lecturer, password } = await registerLecturer(app, { email: 'me@example.com' });
    const token = await firebaseSignIn('me@example.com', password);
    const res = await request(app).get('/api/v1/auth/me').set(auth(token));
    expect(res.status).toBe(200);
    expect(res.body.lecturer).toMatchObject({ id: lecturer.id, email: 'me@example.com' });
  });

  it('403 PROFILE_REQUIRED for a Firebase account without a teacher profile', async () => {
    const { idToken } = await firebaseSignUp('half@example.com');
    const res = await request(app).get('/api/v1/auth/me').set(auth(idToken));
    expect(res.status).toBe(403);
    expect(res.body.error.code).toBe('PROFILE_REQUIRED');
  });

  it.each([
    ['no header', undefined],
    ['garbage token', 'Bearer not-a-jwt'],
    ['wrong scheme', 'Basic abc'],
  ])('401 with %s', async (_name, header) => {
    const req = request(app).get('/api/v1/auth/me');
    if (header) req.set('Authorization', header);
    const res = await req;
    expect(res.status).toBe(401);
    expect(res.body.error.code).toBe('UNAUTHORIZED');
  });

  it('401 for a token issued for another Firebase project', async () => {
    const { lecturer } = await registerLecturer(app);
    const res = await request(app).get('/api/v1/auth/me').set(auth(foreignToken(lecturer.id)));
    expect(res.status).toBe(401);
  });

  it('403 once the teacher profile has been deleted', async () => {
    const { token, lecturer } = await registerLecturer(app);
    await col.teachers().doc(lecturer.id).delete();
    const res = await request(app).get('/api/v1/auth/me').set(auth(token));
    expect(res.status).toBe(403);
  });
});
