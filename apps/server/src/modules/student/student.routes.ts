import { Router } from 'express';
import { z } from 'zod';
import { AppError } from '../../lib/errors';
import { col, iso, now, responsesOf, studentFavoritesOf, studentSessionsOf } from '../../lib/firebase';
import type { FavoriteQuestionDoc } from '../../lib/models';
import { hashToken } from '../../lib/tokens';
import { DocId, parse } from '../../lib/validate';
import { requireStudent, studentIdOf } from '../../middleware/auth';
import { isRevealed, loadSession } from '../sessions/session.service';

const AddFavoriteBody = z.object({
  sessionId: DocId,
  slideId: DocId,
  participantToken: z.string().min(16).max(128).optional(),
});

export const studentRouter = Router();
studentRouter.use(requireStudent);

/** Classes & test sessions joined by this student account, newest first. */
studentRouter.get('/history', async (req, res) => {
  const sid = studentIdOf(req);
  const snap = await studentSessionsOf(sid).get();
  const entries = snap.docs
    .map((d) => d.data())
    .sort((a, b) => b.joinedAt.toMillis() - a.joinedAt.toMillis());

  const history = await Promise.all(
    entries.map(async (entry) => {
      const session = await loadSession(entry.sessionId);
      if (!session) {
        return {
          sessionId: entry.sessionId,
          presentationTitle: entry.presentationTitle,
          code: entry.code,
          status: 'ENDED',
          joinedAt: iso(entry.joinedAt),
          endedAt: null,
          score: { correct: 0, totalQuiz: 0, answered: 0, totalSlides: 0 },
        };
      }
      const respSnap = await responsesOf(session.id).where('participantId', '==', entry.participantId).get();
      const chosenBySlide = new Map<string, string>();
      for (const r of respSnap.docs) chosenBySlide.set(r.data().slideId, r.data().optionId);

      let correct = 0;
      let totalQuiz = 0;
      let answered = 0;
      const ended = session.status === 'ENDED';
      for (const slide of session.slides) {
        const chosen = chosenBySlide.get(slide.id);
        if (chosen) answered++;
        if (slide.type === 'QUIZ') {
          totalQuiz++;
          if (ended || isRevealed(session, slide.id)) {
            const correctId = slide.options.find((o) => o.isCorrect)?.id;
            if (chosen && correctId && chosen === correctId) correct++;
          }
        }
      }

      return {
        sessionId: session.id,
        presentationTitle: session.presentationTitle,
        code: session.code,
        status: session.status,
        joinedAt: iso(entry.joinedAt),
        endedAt: iso(session.endedAt),
        score: {
          correct,
          totalQuiz,
          answered,
          totalSlides: session.slides.length,
        },
      };
    }),
  );

  res.json({ history });
});

/** Favorite class questions saved by this student. */
studentRouter.get('/favorites', async (req, res) => {
  const sid = studentIdOf(req);
  const snap = await studentFavoritesOf(sid).get();
  const docs = snap.docs.map((d) => d.data()).sort((a, b) => b.savedAt.toMillis() - a.savedAt.toMillis());

  // Cache session lookups for visibility check (only show correct answers once ended/revealed).
  const sessionCache = new Map<string, Awaited<ReturnType<typeof loadSession>>>();
  const favorites = await Promise.all(
    docs.map(async (f) => {
      if (!sessionCache.has(f.sessionId)) {
        sessionCache.set(f.sessionId, await loadSession(f.sessionId));
      }
      const session = sessionCache.get(f.sessionId);
      const canShowAnswer = !session || session.status === 'ENDED' || isRevealed(session, f.slideId);
      const correctOptionId = canShowAnswer && f.type === 'QUIZ' ? (f.options.find((o) => o.isCorrect)?.id ?? null) : null;
      const isCorrect =
        canShowAnswer && f.type === 'QUIZ' && f.selectedOptionId && correctOptionId
          ? f.selectedOptionId === correctOptionId
          : null;

      return {
        slideId: f.slideId,
        sessionId: f.sessionId,
        presentationTitle: f.presentationTitle,
        question: f.question,
        type: f.type,
        imageUrl: f.imageUrl ?? null,
        options: f.options.map((o) => ({
          id: o.id,
          label: o.label,
          ...(canShowAnswer ? { isCorrect: o.isCorrect } : {}),
        })),
        selectedOptionId: f.selectedOptionId,
        correctOptionId,
        isCorrect,
        answerAvailable: canShowAnswer,
        savedAt: iso(f.savedAt),
      };
    }),
  );

  res.json({ favorites });
});

/** Bookmark / mark a class question into this student's favorite list. */
studentRouter.post('/favorites', async (req, res) => {
  const sid = studentIdOf(req);
  const { sessionId, slideId, participantToken } = parse(AddFavoriteBody, req.body);

  const session = await loadSession(sessionId);
  if (!session) throw AppError.notFound('Session not found');
  const slide = session.slides.find((s) => s.id === slideId);
  if (!slide) throw AppError.notFound('Question not found in this session');

  let participantId: string | null = (await studentSessionsOf(sid).doc(sessionId).get()).data()?.participantId ?? null;
  if (!participantId && participantToken) {
    const p = (await col.participants().doc(hashToken(participantToken)).get()).data();
    if (p && p.sessionId === sessionId) {
      participantId = p.participantId;
      await studentSessionsOf(sid).doc(sessionId).set({
        sessionId: session.id,
        presentationTitle: session.presentationTitle,
        code: session.code,
        participantId,
        joinedAt: now(),
      }, { merge: true });
    }
  }
  if (!participantId) {
    throw new AppError(403, 'FORBIDDEN', 'Join this session first to save its questions');
  }

  const respSnap = await responsesOf(sessionId).doc(`${slideId}_${participantId}`).get();
  const selectedOptionId = respSnap.data()?.optionId ?? null;

  const doc: FavoriteQuestionDoc = {
    slideId: slide.id,
    sessionId: session.id,
    presentationTitle: session.presentationTitle,
    question: slide.question,
    type: slide.type,
    imageUrl: slide.imageUrl ?? null,
    options: slide.options,
    selectedOptionId,
    savedAt: now(),
  };
  await studentFavoritesOf(sid).doc(slide.id).set(doc);

  const canShowAnswer = session.status === 'ENDED' || isRevealed(session, slide.id);
  const correctOptionId = canShowAnswer && doc.type === 'QUIZ' ? (doc.options.find((o) => o.isCorrect)?.id ?? null) : null;
  res.status(201).json({
    favorite: {
      slideId: doc.slideId,
      sessionId: doc.sessionId,
      presentationTitle: doc.presentationTitle,
      question: doc.question,
      type: doc.type,
      imageUrl: doc.imageUrl,
      options: doc.options.map((o) => ({
        id: o.id,
        label: o.label,
        ...(canShowAnswer ? { isCorrect: o.isCorrect } : {}),
      })),
      selectedOptionId: doc.selectedOptionId,
      correctOptionId,
      isCorrect:
        canShowAnswer && doc.type === 'QUIZ' && doc.selectedOptionId && correctOptionId
          ? doc.selectedOptionId === correctOptionId
          : null,
      answerAvailable: canShowAnswer,
      savedAt: iso(doc.savedAt),
    },
  });
});

/** Remove a question from this student's favorite list. */
studentRouter.delete('/favorites/:slideId', async (req, res) => {
  const sid = studentIdOf(req);
  const { slideId } = parse(z.object({ slideId: DocId }), req.params);
  await studentFavoritesOf(sid).doc(slideId).delete();
  res.status(204).end();
});

