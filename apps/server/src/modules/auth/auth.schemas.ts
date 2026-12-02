import { z } from 'zod';

/** Sign-up itself happens in Firebase Auth; this creates the teacher profile for that account. */
export const RegisterBody = z.object({
  name: z.string().trim().min(1, 'Name is required').max(100),
});

export const UpdateMeBody = z
  .object({
    name: z.string().trim().min(1, 'Name is required').max(100).optional(),
    avatarUrl: z.url({ protocol: /^https$/, message: 'Avatar must be an https URL' }).max(500).nullable().optional(),
  })
  .refine((v) => Object.keys(v).length > 0, { message: 'Nothing to update' });
