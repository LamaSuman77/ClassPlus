import { z } from 'zod';
import { isValidImageUrl } from '../../lib/cloudinary';

/** Sign-up itself happens in Firebase Auth; this creates the teacher profile for that account. */
export const RegisterBody = z.object({
  name: z.string().trim().min(1, 'Name is required').max(100),
});

export const UpdateMeBody = z
  .object({
    name: z.string().trim().min(1, 'Name is required').max(100).optional(),
    avatarUrl: z
      .string()
      .max(500)
      .refine(isValidImageUrl, 'Avatar must be an https URL')
      .nullable()
      .optional(),
  })
  .refine((v) => Object.keys(v).length > 0, { message: 'Nothing to update' });
