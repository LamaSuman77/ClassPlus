// Firestore document shapes. See README "Data model" for the collection layout.
import type { Timestamp } from 'firebase-admin/firestore';

export type SlideType = 'POLL' | 'QUIZ';
export type SessionStatus = 'WAITING' | 'LIVE' | 'ENDED';
export type PulseValue = 'FOLLOWING' | 'LOST';
export type AdminRole = 'main_admin' | 'admin';

/** admins/{uid}: system administrators (main_admin can add/remove admins). */
export interface AdminDoc {
  name: string;
  email: string;
  role: AdminRole;
  createdAt: Timestamp;
  createdBy: string | null;
}

/** teachers/{uid}: same shape as the team's Firebase backend, plus avatarUrl. */
export interface TeacherDoc {
  name: string;
  email: string;
  role: 'teacher';
  avatarUrl: string | null;
  createdAt: Timestamp;
}

/** students/{uid}: optional student account for saving class/test history & favorite questions. */
export interface StudentDoc {
  name: string;
  email: string;
  role: 'student';
  createdAt: Timestamp;
}

/** students/{uid}/sessions/{sessionId}: links a student account to a session they joined. */
export interface StudentSessionDoc {
  sessionId: string;
  presentationTitle: string;
  code: string;
  participantId: string;
  joinedAt: Timestamp;
}

/** students/{uid}/favorites/{slideId}: a question bookmarked by the student. */
export interface FavoriteQuestionDoc {
  slideId: string;
  sessionId: string;
  presentationTitle: string;
  question: string;
  type: SlideType;
  imageUrl: string | null;
  options: OptionDoc[];
  selectedOptionId: string | null;
  savedAt: Timestamp;
}

/** presentations/{id} */
export interface PresentationDoc {
  lecturerId: string;
  title: string;
  slideCount: number;
  /** Set while a session of this presentation is waiting or live; editing is blocked meanwhile. */
  activeSessionId: string | null;
  createdAt: Timestamp;
  updatedAt: Timestamp;
}

/** Stored inside the slide (2–6 per slide); array order is the display order. */
export interface OptionDoc {
  id: string;
  label: string;
  isCorrect: boolean;
}

/** slides/{id}. `order` is contiguous 0..n-1 within the presentation. */
export interface SlideDoc {
  presentationId: string;
  lecturerId: string;
  order: number;
  type: SlideType;
  question: string;
  imageUrl: string | null;
  options: OptionDoc[];
  createdAt: Timestamp;
  updatedAt: Timestamp;
}

export interface SessionSlide {
  id: string;
  order: number;
  type: SlideType;
  question: string;
  imageUrl: string | null;
  options: OptionDoc[];
}

/**
 * sessions/{id}. The presentation's slides are copied in when the session is created (the
 * presentation can't be edited while a session is active), so the summary always shows what
 * was actually asked.
 */
export interface SessionDoc {
  presentationId: string;
  lecturerId: string;
  presentationTitle: string;
  code: string;
  status: SessionStatus;
  currentSlideId: string | null;
  showResultsToStudents: boolean;
  /** QUIZ slides whose correct answer was shown to students (answers to them are closed). */
  revealedSlideIds?: string[];
  slides: SessionSlide[];
  startedAt: Timestamp;
  endedAt: Timestamp | null;
}

/** sessionCodes/{code} */
export interface SessionCodeDoc {
  sessionId: string;
}

/** participants/{sha256(token)}: anonymous student, optionally linked to a student account. */
export interface ParticipantDoc {
  sessionId: string;
  participantId: string;
  studentId?: string | null;
  joinedAt: Timestamp;
}

/** sessions/{id}/responses/{slideId}_{participantId} */
export interface ResponseDoc {
  slideId: string;
  optionId: string;
  participantId: string;
  updatedAt: Timestamp;
}

/**
 * sessions/{id}/pulse/{round}_{participantId}. A pulse belongs to one "round": the slide that
 * was on screen when it was sent ('waiting' before the first slide). A new slide starts a new
 * round, so an old "I'm lost" no longer counts once the lecturer has moved on.
 */
export interface PulseDoc {
  round: string;
  participantId: string;
  state: PulseValue;
  updatedAt: Timestamp;
}
