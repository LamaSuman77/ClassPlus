import type { z } from 'zod';
import { destroyImage, verifyUploadedImage } from '../../lib/cloudinary';
import { AppError } from '../../lib/errors';
import { col, db, newId, now } from '../../lib/firebase';
import type { OptionDoc, SlideDoc } from '../../lib/models';
import {
  assertNoActiveSession,
  getOwnedPresentation,
  publicSlide,
  slidesOf,
  type WithId,
} from '../presentations/presentation.service';
import {
  type CreateSlideBody,
  MAX_SLIDES_PER_PRESENTATION,
  slideRuleIssues,
  type UpdateSlideBody,
} from './slide.schemas';

type CreateInput = z.infer<typeof CreateSlideBody>;
type UpdateInput = z.infer<typeof UpdateSlideBody>;

const slideNotFound = () => AppError.notFound('Slide not found');

/** Loads a slide of one of the lecturer's presentations (404 otherwise). */
async function getOwnedSlide(lecturerId: string, slideId: string): Promise<WithId<SlideDoc>> {
  const snap = await col.slides().doc(slideId).get();
  const data = snap.data();
  if (!data || data.lecturerId !== lecturerId) throw slideNotFound();
  return { ...data, id: snap.id };
}

function buildSlideDoc(
  lecturerId: string,
  presentationId: string,
  order: number,
  input: CreateInput,
  imageUrl: string | null,
  at: FirebaseFirestore.Timestamp,
): SlideDoc {
  return {
    presentationId,
    lecturerId,
    order,
    type: input.type,
    question: input.question,
    imageUrl,
    options: input.options.map((o) => ({ id: newId(), label: o.label, isCorrect: o.isCorrect })),
    createdAt: at,
    updatedAt: at,
  };
}

export async function createSlide(lecturerId: string, presentationId: string, input: CreateInput) {
  assertNoActiveSession(await getOwnedPresentation(lecturerId, presentationId));
  const imageUrl = input.imageUrl ? await verifyUploadedImage(input.imageUrl, 'slide', lecturerId) : null;

  return db.runTransaction(async (tx) => {
    // Re-checked inside the transaction so a session started meanwhile still blocks the edit.
    const presentation = await getOwnedPresentation(lecturerId, presentationId, tx);
    assertNoActiveSession(presentation);
    if (presentation.slideCount >= MAX_SLIDES_PER_PRESENTATION) {
      throw new AppError(400, 'VALIDATION_ERROR', `A presentation can have at most ${MAX_SLIDES_PER_PRESENTATION} slides`);
    }
    const at = now();
    const ref = col.slides().doc();
    const slide = buildSlideDoc(lecturerId, presentationId, presentation.slideCount, input, imageUrl, at);
    tx.create(ref, slide);
    tx.update(col.presentations().doc(presentationId), { slideCount: presentation.slideCount + 1, updatedAt: at });
    return publicSlide({ ...slide, id: ref.id });
  });
}

export async function createSlidesBatch(lecturerId: string, presentationId: string, inputs: CreateInput[]) {
  assertNoActiveSession(await getOwnedPresentation(lecturerId, presentationId));
  const imageUrls = await Promise.all(
    inputs.map((input) => (input.imageUrl ? verifyUploadedImage(input.imageUrl, 'slide', lecturerId) : Promise.resolve(null))),
  );

  return db.runTransaction(async (tx) => {
    const presentation = await getOwnedPresentation(lecturerId, presentationId, tx);
    assertNoActiveSession(presentation);
    if (presentation.slideCount + inputs.length > MAX_SLIDES_PER_PRESENTATION) {
      throw new AppError(400, 'VALIDATION_ERROR', `A presentation can have at most ${MAX_SLIDES_PER_PRESENTATION} slides`);
    }
    const at = now();
    const created: Array<WithId<SlideDoc>> = [];
    inputs.forEach((input, i) => {
      const ref = col.slides().doc();
      const slide = buildSlideDoc(lecturerId, presentationId, presentation.slideCount + i, input, imageUrls[i] ?? null, at);
      tx.create(ref, slide);
      created.push({ ...slide, id: ref.id });
    });
    tx.update(col.presentations().doc(presentationId), {
      slideCount: presentation.slideCount + inputs.length,
      updatedAt: at,
    });
    return created.map(publicSlide);
  });
}

export async function updateSlide(lecturerId: string, slideId: string, input: UpdateInput) {
  const slide = await getOwnedSlide(lecturerId, slideId);
  assertNoActiveSession(await getOwnedPresentation(lecturerId, slide.presentationId));

  const type = input.type ?? slide.type;
  const options = input.options ?? slide.options;

  const issues = slideRuleIssues(type, options);
  if (issues.length > 0) {
    throw new AppError(400, 'VALIDATION_ERROR', 'Request validation failed', issues);
  }

  let nextOptions: OptionDoc[] | undefined;
  if (input.options) {
    const existingIds = new Set(slide.options.map((o) => o.id));
    const givenIds = input.options.flatMap((o) => (o.id ? [o.id] : []));
    if (new Set(givenIds).size !== givenIds.length) throw AppError.badRequest('Duplicate option ids');
    const foreign = givenIds.filter((id) => !existingIds.has(id));
    if (foreign.length > 0) throw AppError.badRequest('Option ids must belong to this slide', { ids: foreign });
    nextOptions = input.options.map((o) => ({ id: o.id ?? newId(), label: o.label, isCorrect: o.isCorrect }));
  }

  // Only new images need checking; re-sending the current URL is a no-op.
  let imageUrl = input.imageUrl;
  if (imageUrl && imageUrl !== slide.imageUrl) {
    imageUrl = await verifyUploadedImage(imageUrl, 'slide', lecturerId);
  }

  const changes: Partial<SlideDoc> = {
    ...(input.type !== undefined ? { type: input.type } : {}),
    ...(input.question !== undefined ? { question: input.question } : {}),
    ...(imageUrl !== undefined ? { imageUrl } : {}),
    ...(nextOptions ? { options: nextOptions } : {}),
  };

  const updated = await db.runTransaction(async (tx) => {
    const presentation = await getOwnedPresentation(lecturerId, slide.presentationId, tx);
    assertNoActiveSession(presentation);
    const current = await tx.get(col.slides().doc(slideId));
    if (!current.exists) throw slideNotFound();
    const at = now();
    tx.update(current.ref, { ...changes, updatedAt: at });
    tx.update(col.presentations().doc(slide.presentationId), { updatedAt: at });
    return { ...current.data()!, ...changes, id: slideId };
  });
  if (imageUrl !== undefined && slide.imageUrl && slide.imageUrl !== imageUrl) void destroyImage(slide.imageUrl);
  return publicSlide(updated);
}

export async function deleteSlide(lecturerId: string, slideId: string) {
  const slide = await getOwnedSlide(lecturerId, slideId);

  await db.runTransaction(async (tx) => {
    const presentation = await getOwnedPresentation(lecturerId, slide.presentationId, tx);
    assertNoActiveSession(presentation);
    const slides = await slidesOf(slide.presentationId, tx);
    if (!slides.some((s) => s.id === slideId)) throw slideNotFound();
    tx.delete(col.slides().doc(slideId));
    // Keep order contiguous (0..n-1).
    const remaining = slides.filter((s) => s.id !== slideId);
    remaining.forEach((s, i) => {
      if (s.order !== i) tx.update(col.slides().doc(s.id), { order: i });
    });
    tx.update(col.presentations().doc(slide.presentationId), { slideCount: remaining.length, updatedAt: now() });
  });
  if (slide.imageUrl) void destroyImage(slide.imageUrl);
}

/** slideIds must be exactly the presentation's slides, in the new order. */
export async function reorderSlides(lecturerId: string, presentationId: string, slideIds: string[]) {
  return db.runTransaction(async (tx) => {
    const presentation = await getOwnedPresentation(lecturerId, presentationId, tx);
    assertNoActiveSession(presentation);
    const current = await slidesOf(presentationId, tx);
    const byId = new Map(current.map((s) => [s.id, s]));
    const sameSet = slideIds.length === byId.size && slideIds.every((id) => byId.has(id));
    if (!sameSet) {
      throw AppError.badRequest('slideIds must list every slide of this presentation exactly once');
    }
    const at = now();
    slideIds.forEach((id, i) => tx.update(col.slides().doc(id), { order: i, updatedAt: at }));
    tx.update(col.presentations().doc(presentationId), { updatedAt: at });
    return slideIds.map((id, i) => publicSlide({ ...byId.get(id)!, order: i }));
  });
}
