import request from 'supertest';
import { createApp } from '../src/app';
import { col, now } from '../src/lib/firebase';
import { auth, firebaseSignIn, firebaseSignUp, pollSlide, registerLecturer, resetDb } from './helpers';

const app = createApp();

beforeEach(resetDb);

async function createMainAdmin() {
  const email = `main-admin-${Date.now()}@example.com`;
  const { idToken, uid } = await firebaseSignUp(email, 'AdminPass123!');
  await col.admins().doc(uid).set({
    name: 'Main Admin',
    email,
    role: 'main_admin',
    createdAt: now(),
    createdBy: null,
  });
  return { token: idToken, uid, email };
}

describe('Admin API & role hierarchy', () => {
  it('blocks non-admins from admin routes', async () => {
    const { token } = await registerLecturer(app);
    const res = await request(app).get('/api/v1/admin/overview').set(auth(token));
    expect(res.status).toBe(403);
    expect(res.body.error.code).toBe('ADMIN_REQUIRED');
  });

  it('shows running sessions, students, and teacher login counts in overview', async () => {
    const main = await createMainAdmin();
    const { token: tToken, lecturer } = await registerLecturer(app, { name: 'Ada Lovelace' });
    const pres = await request(app).post('/api/v1/presentations').set(auth(tToken)).send({ title: 'Algorithms' });
    await request(app).post(`/api/v1/presentations/${pres.body.id}/slides`).set(auth(tToken)).send(pollSlide);
    const sess = await request(app).post('/api/v1/sessions').set(auth(tToken)).send({ presentationId: pres.body.id });
    await request(app).post('/api/v1/join').send({ code: sess.body.code });

    const overview = await request(app).get('/api/v1/admin/overview').set(auth(main.token));
    expect(overview.status).toBe(200);
    expect(overview.body.runningSessionsCount).toBe(1);
    expect(overview.body.activeStudentsCount).toBe(1);
    expect(overview.body.teachersCount).toBe(1);
    expect(overview.body.authUsersCount).toBe(2);
    expect(overview.body.runningSessions[0]).toMatchObject({
      code: sess.body.code,
      presentationTitle: 'Algorithms',
      lecturerId: lecturer.id,
      participantsCount: 1,
    });

    // Force-end the session
    const endRes = await request(app).post(`/api/v1/admin/sessions/${sess.body.sessionId}/end`).set(auth(main.token));
    expect(endRes.status).toBe(200);

    const after = await request(app).get('/api/v1/admin/overview').set(auth(main.token));
    expect(after.body.runningSessionsCount).toBe(0);
  });

  it('allows admin to create, update, disable, and delete teachers', async () => {
    const main = await createMainAdmin();

    const created = await request(app)
      .post('/api/v1/admin/teachers')
      .set(auth(main.token))
      .send({ name: 'Grace Hopper', email: 'grace@example.com', password: 'Password123!' });
    expect(created.status).toBe(201);
    const teacherId = created.body.teacher.id as string;

    const updated = await request(app)
      .patch(`/api/v1/admin/teachers/${teacherId}`)
      .set(auth(main.token))
      .send({ name: 'Dr. Grace Hopper', disabled: true });
    expect(updated.status).toBe(200);
    expect(updated.body.teacher.name).toBe('Dr. Grace Hopper');
    expect(updated.body.teacher.disabled).toBe(true);

    const list = await request(app).get('/api/v1/admin/teachers').set(auth(main.token));
    expect(list.status).toBe(200);
    expect(list.body.teachers).toHaveLength(1);
    expect(list.body.teachers[0].disabled).toBe(true);

    const del = await request(app).delete(`/api/v1/admin/teachers/${teacherId}`).set(auth(main.token));
    expect(del.status).toBe(204);

    const afterDel = await request(app).get('/api/v1/admin/teachers').set(auth(main.token));
    expect(afterDel.body.teachers).toHaveLength(0);
  });

  it('allows ONLY the main admin to add and remove another admin', async () => {
    const main = await createMainAdmin();

    // Main admin creates a secondary admin
    const added = await request(app)
      .post('/api/v1/admin/admins')
      .set(auth(main.token))
      .send({ name: 'Sub Admin', email: 'subadmin@example.com', password: 'Password123!' });
    expect(added.status).toBe(201);
    expect(added.body.admin.isMainAdmin).toBe(false);
    const subId = added.body.admin.id as string;

    // Secondary admin signs in and checks /auth/session
    const subToken = await firebaseSignIn('subadmin@example.com', 'Password123!');
    const sessRes = await request(app).get('/api/v1/auth/session').set(auth(subToken));
    expect(sessRes.status).toBe(200);
    expect(sessRes.body.role).toBe('admin');
    expect(sessRes.body.admin.isMainAdmin).toBe(false);

    // Secondary admin CANNOT add another admin
    const forbiddenAdd = await request(app)
      .post('/api/v1/admin/admins')
      .set(auth(subToken))
      .send({ name: 'Third Admin', email: 'third@example.com', password: 'Password123!' });
    expect(forbiddenAdd.status).toBe(403);
    expect(forbiddenAdd.body.error.code).toBe('MAIN_ADMIN_REQUIRED');

    // Secondary admin CANNOT delete an admin
    const forbiddenDel = await request(app).delete(`/api/v1/admin/admins/${main.uid}`).set(auth(subToken));
    expect(forbiddenDel.status).toBe(403);
    expect(forbiddenDel.body.error.code).toBe('MAIN_ADMIN_REQUIRED');

    // Main admin CAN remove the secondary admin
    const okDel = await request(app).delete(`/api/v1/admin/admins/${subId}`).set(auth(main.token));
    expect(okDel.status).toBe(204);
  });
});

