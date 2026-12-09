import request from 'supertest';
import { createApp } from '../src/app';
import { endSession } from '../src/modules/sessions/session.service';
import { auth, firebaseSignUp, pollSlide, quizSlide, registerLecturer, resetDb } from './helpers';

const app = createApp();

beforeEach(resetDb);

async function registerStudent(email = `student-${Date.now()}@example.com`, name = 'Aarav Gurung') {
  const { idToken, uid } = await firebaseSignUp(email, 'Password123!');
  const res = await request(app).post('/api/v1/auth/student/register').set(auth(idToken)).send({ name });
  expect(res.status).toBe(201);
  return { token: idToken, uid, student: res.body.student as { id: string; name: string; email: string } };
}

describe('Student accounts, history, favorites, and end-of-session review', () => {
  it('registers student, records session history, blocks early review, and shows right/wrong after session ends', async () => {
    const { token: tToken } = await registerLecturer(app);
    const pres = await request(app).post('/api/v1/presentations').set(auth(tToken)).send({ title: 'Midterm Quiz' });
    const q1 = await request(app)
      .post(`/api/v1/presentations/${pres.body.id}/slides`)
      .set(auth(tToken))
      .send(quizSlide);
    const q2 = await request(app)
      .post(`/api/v1/presentations/${pres.body.id}/slides`)
      .set(auth(tToken))
      .send(pollSlide);

    const sess = await request(app).post('/api/v1/sessions').set(auth(tToken)).send({ presentationId: pres.body.id });
    const sessionId = sess.body.sessionId as string;
    const code = sess.body.code as string;

    // 1. Logged-in student joins
    const student = await registerStudent();
    const sessCheck = await request(app).get('/api/v1/auth/session').set(auth(student.token));
    expect(sessCheck.status).toBe(200);
    expect(sessCheck.body.role).toBe('student');

    const joinRes = await request(app).post('/api/v1/join').set(auth(student.token)).send({ code });
    expect(joinRes.status).toBe(201);
    const studentPt = joinRes.body.participantToken as string;

    // 2. Guest student joins (no account)
    const guestJoin = await request(app).post('/api/v1/join').send({ code });
    expect(guestJoin.status).toBe(201);
    const guestPt = guestJoin.body.participantToken as string;

    // Record answers directly in Firestore via participants or check pre-end block
    const earlyReview = await request(app)
      .get(`/api/v1/sessions/${sessionId}/review`)
      .set('x-participant-token', guestPt);
    expect(earlyReview.status).toBe(409);
    expect(earlyReview.body.error.code).toBe('SESSION_NOT_ENDED');

    // History lists the active session
    const histLive = await request(app).get('/api/v1/student/history').set(auth(student.token));
    expect(histLive.status).toBe(200);
    expect(histLive.body.history).toHaveLength(1);
    expect(histLive.body.history[0].presentationTitle).toBe('Midterm Quiz');

    // Bookmark q1 during class
    const favAdd = await request(app)
      .post('/api/v1/student/favorites')
      .set(auth(student.token))
      .send({ sessionId, slideId: q1.body.id });
    expect(favAdd.status).toBe(201);
    // While session is live and unrevealed, favorite must not leak correctOptionId
    expect(favAdd.body.favorite.answerAvailable).toBe(false);
    expect(favAdd.body.favorite.correctOptionId).toBeNull();

    // Write responses for both students and end the session
    const { col, responsesOf, now } = await import('../src/lib/firebase');
    const { hashToken } = await import('../src/lib/tokens');
    const studentPartId = (await col.participants().doc(hashToken(studentPt)).get()).data()!.participantId;
    const guestPartId = (await col.participants().doc(hashToken(guestPt)).get()).data()!.participantId;
    const correctOptId = (q1.body.options as Array<{ id: string; isCorrect: boolean }>).find((o) => o.isCorrect)!.id;
    const wrongOptId = (q1.body.options as Array<{ id: string; isCorrect: boolean }>).find((o) => !o.isCorrect)!.id;

    await responsesOf(sessionId).doc(`${q1.body.id}_${studentPartId}`).set({
      slideId: q1.body.id,
      optionId: correctOptId,
      participantId: studentPartId,
      updatedAt: now(),
    });
    await responsesOf(sessionId).doc(`${q1.body.id}_${guestPartId}`).set({
      slideId: q1.body.id,
      optionId: wrongOptId,
      participantId: guestPartId,
      updatedAt: now(),
    });
    await responsesOf(sessionId).doc(`${q2.body.id}_${guestPartId}`).set({
      slideId: q2.body.id,
      optionId: q2.body.options[0].id,
      participantId: guestPartId,
      updatedAt: now(),
    });

    await endSession(sessionId);

    // Guest student reviews answers via x-participant-token -> sees wrong answer & correct answer
    const guestReview = await request(app)
      .get(`/api/v1/sessions/${sessionId}/review`)
      .set('x-participant-token', guestPt);
    expect(guestReview.status).toBe(200);
    expect(guestReview.body.score).toMatchObject({ correct: 0, totalQuiz: 1, answered: 2, totalSlides: 2 });
    expect(guestReview.body.questions[0]).toMatchObject({
      slideId: q1.body.id,
      selectedOptionId: wrongOptId,
      correctOptionId: correctOptId,
      isCorrect: false,
    });

    // Logged-in student reviews via Bearer token -> sees right answer
    const studentReview = await request(app)
      .get(`/api/v1/sessions/${sessionId}/review`)
      .set(auth(student.token));
    expect(studentReview.status).toBe(200);
    expect(studentReview.body.score).toMatchObject({ correct: 1, totalQuiz: 1, answered: 1, totalSlides: 2 });
    expect(studentReview.body.questions[0]).toMatchObject({
      selectedOptionId: correctOptId,
      correctOptionId: correctOptId,
      isCorrect: true,
    });

    // Favorites now reveal the answer after session ended, and can be deleted
    const favList = await request(app).get('/api/v1/student/favorites').set(auth(student.token));
    expect(favList.status).toBe(200);
    expect(favList.body.favorites).toHaveLength(1);
    expect(favList.body.favorites[0].answerAvailable).toBe(true);
    expect(favList.body.favorites[0].correctOptionId).toBe(correctOptId);

    const favDel = await request(app).delete(`/api/v1/student/favorites/${q1.body.id}`).set(auth(student.token));
    expect(favDel.status).toBe(204);
    const favAfter = await request(app).get('/api/v1/student/favorites').set(auth(student.token));
    expect(favAfter.body.favorites).toHaveLength(0);
  });
});

