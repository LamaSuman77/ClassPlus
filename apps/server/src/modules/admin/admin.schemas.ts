import { z } from 'zod';

const Name = z.string().trim().min(1, 'Name is required').max(100);
const Email = z.string().trim().toLowerCase().email('Enter a valid email address');
const Password = z.string().min(8, 'Password must be at least 8 characters').max(128);

export const CreateTeacherBody = z.object({
  name: Name,
  email: Email,
  password: Password,
});

export const UpdateTeacherBody = z
  .object({
    name: Name.optional(),
    email: Email.optional(),
    password: Password.optional(),
    disabled: z.boolean().optional(),
  })
  .refine((v) => Object.keys(v).length > 0, { message: 'Nothing to update' });

export const CreateAdminBody = z.object({
  name: Name,
  email: Email,
  password: Password.optional(),
});

