import { Router } from 'express';
import { z } from 'zod';
import { destroyImage } from '../../lib/cloudinary';
import { AppError } from '../../lib/errors';
import { col, db, deleteQuery, iso, now } from '../../lib/firebase';
import type { PresentationDoc } from '../../lib/models';
import { IdParam, parse } from '../../lib/validate';
import { lecturerIdOf, requireLecturer } from '../../middleware/auth';
import { createSlide, createSlidesBatch, reorderSlides } from '../slides/slide.service';
import { CreateSlideBody, CreateSlidesBatchBody, ReorderBody } from '../slides/slide.schemas';
import { assertNoActiveSession, getOwnedPresentation, presentationDetail, slidesOf } from './presentation.service';

const Title = z.string().trim().min(1, 'Title is required').max(150);
const CreatePresentationBody = z.object({ title: Title });
const UpdatePresentationBody = z.object({ title: Title });

export const presentationsRouter = Router();
presentationsRouter.use(requireLecturer);

presentationsRouter.get('/', async (req, res) => {
  const snap = await col.presentations().where('lecturerId', '==', lecturerIdOf(req)).get();
  const rows = snap.docs
    .map((d) => ({ id: d.id, ...d.data() }))
    .sort((a, b) => b.updatedAt.toMillis() - a.updatedAt.toMillis())
    .map((p) => ({
      id: p.id,
      title: p.title,
      createdAt: iso(p.createdAt),
      updatedAt: iso(p.updatedAt),
      slideCount: p.slideCount,
    }));
  res.json(rows);
});

presentationsRouter.post('/', async (req, res) => {
  const body = parse(CreatePresentationBody, req.body);
  const at = now();
  const data: PresentationDoc = {
    lecturerId: lecturerIdOf(req),
    title: body.title,
    slideCount: 0,
    activeSessionId: null,
    createdAt: at,
    updatedAt: at,
  };
  const ref = await col.presentations().add(data);
  res.status(201).json(await presentationDetail({ ...data, id: ref.id }));
});

presentationsRouter.get('/:id', async (req, res) => {
  const { id } = parse(IdParam, req.params);
  res.json(await presentationDetail(await getOwnedPresentation(lecturerIdOf(req), id)));
});

presentationsRouter.patch('/:id', async (req, res) => {
  const { id } = parse(IdParam, req.params);
  const body = parse(UpdatePresentationBody, req.body);
  const presentation = await getOwnedPresentation(lecturerIdOf(req), id);
  const changes = { title: body.title, updatedAt: now() };
  await col.presentations().doc(id).update(changes);
  res.json(await presentationDetail({ ...presentation, ...changes }));
});

/** Deletes the presentation with its slides and past sessions (answers, pulse, participants). */
presentationsRouter.delete('/:id', async (req, res) => {
  const { id } = parse(IdParam, req.params);
  const presentation = await getOwnedPresentation(lecturerIdOf(req), id);
  assertNoActiveSession(presentation);

  const slides = await slidesOf(id);
  const sessions = await col.sessions().where('presentationId', '==', id).get();
  for (const s of sessions.docs) {
    await deleteQuery(col.participants().where('sessionId', '==', s.id));
    await col.sessionCodes().doc(s.data().code).delete().catch(() => undefined);
    await db.recursiveDelete(s.ref); // the session with its responses and pulse
  }
  await deleteQuery(col.slides().where('presentationId', '==', id));
  await col.presentations().doc(id).delete();

  // Best effort, after the delete succeeded: remove the slides' images from Cloudinary.
  for (const s of slides) if (s.imageUrl) void destroyImage(s.imageUrl);
  res.status(204).end();
});

// --- Slides nested under a presentation ---

presentationsRouter.post('/:id/slides', async (req, res) => {
  const { id } = parse(IdParam, req.params);
  const body = parse(CreateSlideBody, req.body);
  res.status(201).json(await createSlide(lecturerIdOf(req), id, body));
});

presentationsRouter.post('/:id/slides/batch', async (req, res) => {
  const { id } = parse(IdParam, req.params);
  const body = parse(CreateSlidesBatchBody, req.body);
  res.status(201).json({ slides: await createSlidesBatch(lecturerIdOf(req), id, body.slides) });
});

presentationsRouter.patch('/:id/slides/reorder', async (req, res) => {
  const { id } = parse(IdParam, req.params);
  const body = parse(ReorderBody, req.body);
  const slides = await reorderSlides(lecturerIdOf(req), id, body.slideIds);
  if (!slides) throw AppError.notFound('Presentation not found');
  res.json({ slides });
});
