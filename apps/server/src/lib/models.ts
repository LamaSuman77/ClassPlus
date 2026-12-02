// Firestore document shapes. See README "Data model" for the collection layout.
import type { Timestamp } from 'firebase-admin/firestore';

export type SlideType = 'POLL' | 'QUIZ';
export type SessionStatus = 'WAITING' | 'LIVE' | 'ENDED';
export type PulseValue = 'FOLLOWING' | 'LOST';

/** teachers/{uid}: same shape as the team's Firebase backend, plus avatarUrl. */
export interface TeacherDoc {
  name: string;
  email: string;
  role: 'teacher';
  avatarUrl: string | null;
  createdAt: Timestamp;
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
  slides: SessionSlide[];
  startedAt: Timestamp;
  endedAt: Timestamp | null;
}

/** sessionCodes/{code} */
export interface SessionCodeDoc {
  sessionId: string;
}

/** participants/{sha256(token)}: anonymous student, no personal data. */
export interface ParticipantDoc {
  sessionId: string;
  participantId: string;
  joinedAt: Timestamp;
}

/** sessions/{id}/responses/{slideId}_{participantId} */
export interface ResponseDoc {
  slideId: string;
  optionId: string;
  participantId: string;
  updatedAt: Timestamp;
}

/** sessions/{id}/pulse/{participantId} */
export interface PulseDoc {
  state: PulseValue;
  updatedAt: Timestamp;
}
