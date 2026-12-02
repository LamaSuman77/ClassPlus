import { z } from 'zod';

/** Parse or throw ZodError (turned into a 400 VALIDATION_ERROR by the error handler). */
export function parse<S extends z.ZodType>(schema: S, data: unknown): z.infer<S> {
  return schema.parse(data);
}

/** A Firestore document id as we generate them (no slashes or dots, so it can't escape its collection). */
export const DocId = z.string().regex(/^[A-Za-z0-9_-]{1,64}$/, 'Invalid id');

export const IdParam = z.object({ id: DocId });
