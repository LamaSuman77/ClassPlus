import fsp from 'node:fs/promises';
import request from 'supertest';
import { createApp } from '../src/app';
import { env } from '../src/config/env';
import { localPathFromUrl, UPLOADS_ROOT } from '../src/lib/cloudinary';
import { auth, registerLecturer, resetDb } from './helpers';

const app = createApp();

// Minimal valid 1x1 PNG bytes
const TINY_PNG = Buffer.from(
  '89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000a49444154789c63000100000500010d0a2db40000000049454e44ae426082',
  'hex',
);

const originalSecret = env.CLOUDINARY_API_SECRET;

beforeEach(async () => {
  await resetDb();
  env.CLOUDINARY_API_SECRET = '';
});

afterEach(async () => {
  env.CLOUDINARY_API_SECRET = originalSecret;
  await fsp.rm(UPLOADS_ROOT, { recursive: true, force: true });
});

describe('local upload fallback (when Cloudinary secret is unset)', () => {
  it('signs, uploads, saves on lecturer avatar, serves over HTTP, and deletes on replacement', async () => {
    const { token } = await registerLecturer(app);

    const sigRes = await request(app).post('/api/v1/uploads/signature').set(auth(token)).send({ kind: 'avatar' });
    expect(sigRes.status).toBe(200);
    expect(sigRes.body.apiKey).toBe('local');
    expect(sigRes.body.uploadUrl).toMatch(/\/api\/v1\/uploads\/local$/);

    const uploadPath = new URL(sigRes.body.uploadUrl as string).pathname;
    const uploadRes = await request(app)
      .post(uploadPath)
      .field('kind', String(sigRes.body.params.kind))
      .field('lecturerId', String(sigRes.body.params.lecturerId))
      .field('timestamp', String(sigRes.body.params.timestamp))
      .field('signature', String(sigRes.body.signature))
      .attach('file', TINY_PNG, 'avatar.png');

    expect(uploadRes.status).toBe(200);
    const secureUrl = uploadRes.body.secure_url as string;
    expect(secureUrl).toMatch(/\/uploads\/avatars\/.+\.png$/);

    const saveRes = await request(app).patch('/api/v1/auth/me').set(auth(token)).send({ avatarUrl: secureUrl });
    expect(saveRes.status).toBe(200);
    expect(saveRes.body.lecturer.avatarUrl).toBe(secureUrl);

    const staticRes = await request(app).get(new URL(secureUrl).pathname);
    expect(staticRes.status).toBe(200);

    // Removing the avatar removes the file from disk
    const localInfo = localPathFromUrl(secureUrl)!;
    const removeRes = await request(app).patch('/api/v1/auth/me').set(auth(token)).send({ avatarUrl: null });
    expect(removeRes.status).toBe(200);
    await new Promise((r) => setTimeout(r, 30));
    await expect(fsp.stat(localInfo.filePath)).rejects.toThrow();
  });
});

