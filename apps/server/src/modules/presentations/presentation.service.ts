import type { Transaction } from 'firebase-admin/firestore';
import { AppError } from '../../lib/errors';
import { col, iso } from '../../lib/firebase';
import type { PresentationDoc, SlideDoc } from '../../lib/models';

export type WithId<T> = T & { id: string };

/** Public shape of a slide (same as before the move to Firestore). */
export function publicSlide(s: WithId<SlideDoc>) {
  return {
    id: s.id,
    order: s.order,
    type: s.type,
    question: s.question,
    imageUrl: s.imageUrl ?? null,
    options: s.options.map((o, i) => ({ id: o.id, order: i, label: o.label, isCorrect: o.isCorrect })),
  };
}

/**
 * Loads a presentation owned by the lecturer. Returns 404 (not 403) for presentations owned
 * by someone else so ids of other lecturers' content are not revealed.
 */
export async function getOwnedPresentation(
  lecturerId: string,
  presentationId: string,
  tx?: Transaction,
): Promise<WithId<PresentationDoc>> {
  const ref = col.presentations().doc(presentationId);
  const snap = tx ? await tx.get(ref) : await ref.get();
  const data = snap.data();
  if (!data || data.lecturerId !== lecturerId) throw AppError.notFound('Presentation not found');
  return { ...data, id: snap.id };
}

/** Content can't change while a session of this presentation is waiting or live. */
export function assertNoActiveSession(presentation: PresentationDoc) {
  if (presentation.activeSessionId) {
    throw new AppError(409, 'SESSION_ACTIVE', 'End the live session before editing this presentation');
  }
}

/** The presentation's slides in order (sorted here, so no composite index is needed). */
export async function slidesOf(presentationId: string, tx?: Transaction): Promise<Array<WithId<SlideDoc>>> {
  const query = col.slides().where('presentationId', '==', presentationId);
  const snap = tx ? await tx.get(query) : await query.get();
  return snap.docs.map((d) => ({ ...d.data(), id: d.id })).sort((a, b) => a.order - b.order);
}

export async function presentationDetail(presentation: WithId<PresentationDoc>) {
  const slides = await slidesOf(presentation.id);
  return {
    id: presentation.id,
    title: presentation.title,
    createdAt: iso(presentation.createdAt),
    updatedAt: iso(presentation.updatedAt),
    slides: slides.map(publicSlide),
  };
}
