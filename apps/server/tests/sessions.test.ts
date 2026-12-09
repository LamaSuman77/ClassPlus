import request from 'supertest';
import { createApp } from '../src/app';
import { Timestamp } from 'firebase-admin/firestore';
import { col, responsesOf } from '../src/lib/firebase';
import * as tokens from '../src/lib/tokens';
import { hashToken } from '../src/lib/tokens';
import { endSession } from '../src/modules/sessions/session.service';
import { auth, pollSlide, quizSlide, registerLecturer, resetDb } from './helpers';

const app = createApp();

beforeEach(resetDb);

async function presentationWithSlides(token: string, slides = [pollSlide, quizSlide]) {
  const p = await request(app).post('/api/v1/presentations').set(auth(token)).send({ title: 'Loops' });
  for (const s of slides) {
    await request(app).post(`/api/v1/presentations/${p.body.id}/slides`).set(auth(token)).send(s).expect(201);
  }
  return p.body.id as string;
}

describe('POST /sessions', () => {
  it('creates a WAITING session with a 6-digit code', async () => {
    const { token } = await registerLecturer(app);
    const presentationId = await presentationWithSlides(token);
    const res = await request(app).post('/api/v1/sessions').set(auth(token)).send({ presentationId });
    expect(res.status).toBe(201);
    expect(res.body).toMatchObject({ sessionId: expect.any(String), status: 'WAITING', resumed: false });
    expect(res.body.code).toMatch(/^\d{6}$/);
  });

  it('resumes the active session instead of creating a second one', async () => {
    const { token } = await registerLecturer(app);
    const presentationId = await presentationWithSlides(token);
    const first = await request(app).post('/api/v1/sessions').set(auth(token)).send({ presentationId });
    const second = await request(app).post('/api/v1/sessions').set(auth(token)).send({ presentationId });
    expect(second.status).toBe(200);
    expect(second.body).toMatchObject({ sessionId: first.body.sessionId, code: first.body.code, resumed: true });
  });

  it('refuses a presentation without slides', async () => {
    const { token } = await registerLecturer(app);
    const presentationId = await presentationWithSlides(token, []);
    const res = await request(app).post('/api/v1/sessions').set(auth(token)).send({ presentationId });
    expect(res.status).toBe(400);
    expect(res.body.error.code).toBe('NO_SLIDES');
  });

  it("404 for someone else's presentation; 401 without auth", async () => {
    const owner = await registerLecturer(app);
    const other = await registerLecturer(app);
    const presentationId = await presentationWithSlides(owner.token);
    await request(app).post('/api/v1/sessions').set(auth(other.token)).send({ presentationId }).expect(404);
    await request(app).post('/api/v1/sessions').send({ presentationId }).expect(401);
  });
});

describe('session code uniqueness', () => {
  afterEach(() => jest.restoreAllMocks());

  it('picks another code while one is taken by an active session, and reuses it after that session ended', async () => {
    const { token } = await registerLecturer(app);
    const a = await presentationWithSlides(token);
    const b = await presentationWithSlides(token);
    const c = await presentationWithSlides(token);
    const codes = jest.spyOn(tokens, 'generateSessionCode');

    codes.mockReturnValueOnce('111111');
    const first = await request(app).post('/api/v1/sessions').set(auth(token)).send({ presentationId: a });
    expect(first.body.code).toBe('111111');

    codes.mockReturnValueOnce('111111').mockReturnValueOnce('222222');
    const second = await request(app).post('/api/v1/sessions').set(auth(token)).send({ presentationId: b });
    expect(second.body.code).toBe('222222');

    await endSession(first.body.sessionId);
    codes.mockReturnValueOnce('111111');
    const third = await request(app).post('/api/v1/sessions').set(auth(token)).send({ presentationId: c });
    expect(third.body.code).toBe('111111');
  });

  it('gives up with 503 after 10 clashes', async () => {
    const { token } = await registerLecturer(app);
    const a = await presentationWithSlides(token);
    const b = await presentationWithSlides(token);
    jest.spyOn(tokens, 'generateSessionCode').mockReturnValue('333333');
    await request(app).post('/api/v1/sessions').set(auth(token)).send({ presentationId: a }).expect(201);
    const res = await request(app).post('/api/v1/sessions').set(auth(token)).send({ presentationId: b });
    expect(res.status).toBe(503);
    expect(res.body.error.code).toBe('CODE_UNAVAILABLE');
  });

  it('unlocks the presentation for editing once the session ended', async () => {
    const { token } = await registerLecturer(app);
    const a = await presentationWithSlides(token);
    const s = await request(app).post('/api/v1/sessions').set(auth(token)).send({ presentationId: a });
    await request(app).post(`/api/v1/presentations/${a}/slides`).set(auth(token)).send(pollSlide).expect(409);
    await endSession(s.body.sessionId);
    await request(app).post(`/api/v1/presentations/${a}/slides`).set(auth(token)).send(pollSlide).expect(201);
  });
});

describe('POST /join', () => {
  async function liveCode() {
    const { token } = await registerLecturer(app);
    const presentationId = await presentationWithSlides(token);
    const res = await request(app).post('/api/v1/sessions').set(auth(token)).send({ presentationId });
    return { token, sessionId: res.body.sessionId as string, code: res.body.code as string };
  }

  it('issues an anonymous participant token and stores only its hash', async () => {
    const { sessionId, code } = await liveCode();
    const res = await request(app).post('/api/v1/join').send({ code });
    expect(res.status).toBe(201);
    expect(res.body).toMatchObject({ sessionId, participantToken: expect.any(String), rejoined: false });
    expect(res.body.participantToken.length).toBeGreaterThanOrEqual(40);

    const participants = await col.participants().where('sessionId', '==', sessionId).get();
    expect(participants.size).toBe(1);
    const [doc] = participants.docs;
    expect(doc!.id).toBe(hashToken(res.body.participantToken));
    expect(JSON.stringify(doc!.data())).not.toContain(res.body.participantToken);
  });

  it('rejoins with the same token instead of creating a new participant', async () => {
    const { sessionId, code } = await liveCode();
    const first = await request(app).post('/api/v1/join').send({ code });
    const again = await request(app).post('/api/v1/join').send({ code, participantToken: first.body.participantToken });
    expect(again.status).toBe(200);
    expect(again.body).toMatchObject({ rejoined: true, participantToken: first.body.participantToken });
    expect((await col.participants().where('sessionId', '==', sessionId).count().get()).data().count).toBe(1);
  });

  it('404 for an unknown code and for an ended session', async () => {
    const { sessionId, code } = await liveCode();
    const unknown = await request(app).post('/api/v1/join').send({ code: code === '000000' ? '000001' : '000000' });
    expect(unknown.status).toBe(404);
    expect(unknown.body.error.code).toBe('SESSION_NOT_FOUND');

    await endSession(sessionId);
    const ended = await request(app).post('/api/v1/join').send({ code });
    expect(ended.status).toBe(404);
  });

  it.each(['12345', '1234567', 'abcdef', ''])('400 for malformed code %p', async (code) => {
    const res = await request(app).post('/api/v1/join').send({ code });
    expect(res.status).toBe(400);
  });
});

describe('GET /sessions/:id and /summary', () => {
  it('returns lecturer state and an empty summary', async () => {
    const { token } = await registerLecturer(app);
    const presentationId = await presentationWithSlides(token);
    const s = await request(app).post('/api/v1/sessions').set(auth(token)).send({ presentationId });

    const state = await request(app).get(`/api/v1/sessions/${s.body.sessionId}`).set(auth(token));
    expect(state.status).toBe(200);
    expect(state.body).toMatchObject({ status: 'WAITING', code: s.body.code, totalSlides: 2, currentSlide: null, participants: 0 });

    const summary = await request(app).get(`/api/v1/sessions/${s.body.sessionId}/summary`).set(auth(token));
    expect(summary.status).toBe(200);
    expect(summary.body.slides).toHaveLength(2);
    expect(summary.body.slides[1]).toMatchObject({ type: 'QUIZ', responses: 0, percentCorrect: 0 });
    expect(summary.body.slides[0].percentCorrect).toBeNull();

    const other = await registerLecturer(app);
    await request(app).get(`/api/v1/sessions/${s.body.sessionId}/summary`).set(auth(other.token)).expect(404);
  });
});

describe('GET /sessions (insights)', () => {
  async function addActivity(sessionId: string, participants: number, responses: number) {
    for (let i = 0; i < participants; i++) {
      await col.participants().doc(`${sessionId}-p${i}`).create({ sessionId, participantId: `p${i}`, joinedAt: Timestamp.now() });
    }
    for (let i = 0; i < responses; i++) {
      await responsesOf(sessionId)
        .doc(`s_${i}`)
        .set({ slideId: 's', optionId: 'o', participantId: `p${i}`, updatedAt: Timestamp.now() });
    }
  }

  it('returns zeros and no recent sessions for a new lecturer', async () => {
    const { token } = await registerLecturer(app);
    const res = await request(app).get('/api/v1/sessions').set(auth(token)).expect(200);
    expect(res.body).toEqual({
      sessions: 0,
      participants: 0,
      responses: 0,
      avgResponsesPerSession: 0,
      weekly: { sessions: 0, participants: 0, responses: 0 },
      monthly: { sessions: 0, participants: 0, responses: 0 },
      recent: [],
      history: [],
    });
  });

  it("totals the lecturer's own sessions, newest first, and ignores other lecturers", async () => {
    const owner = await registerLecturer(app);
    const other = await registerLecturer(app);
    const presentationId = await presentationWithSlides(owner.token);

    const first = await request(app).post('/api/v1/sessions').set(auth(owner.token)).send({ presentationId });
    await addActivity(first.body.sessionId, 3, 5);
    await endSession(first.body.sessionId);
    const second = await request(app).post('/api/v1/sessions').set(auth(owner.token)).send({ presentationId });
    await addActivity(second.body.sessionId, 2, 2);

    const res = await request(app).get('/api/v1/sessions').set(auth(owner.token)).expect(200);
    expect(res.body).toMatchObject({ sessions: 2, participants: 5, responses: 7, avgResponsesPerSession: 4 });
    expect(res.body.recent.map((r: { sessionId: string }) => r.sessionId)).toEqual([
      second.body.sessionId,
      first.body.sessionId,
    ]);
    expect(res.body.recent[1]).toMatchObject({ presentationTitle: 'Loops', status: 'ENDED', participants: 3, responses: 5 });

    const otherRes = await request(app).get('/api/v1/sessions').set(auth(other.token)).expect(200);
    expect(otherRes.body.sessions).toBe(0);
    await request(app).get('/api/v1/sessions').expect(401);
  });
});
