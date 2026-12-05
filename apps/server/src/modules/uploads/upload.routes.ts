import { Router } from 'express';
import multer from 'multer';
import { z } from 'zod';
import {
  cloudinaryConfigured,
  createUploadSignature,
  MAX_IMAGE_BYTES,
  saveLocalUpload,
  verifyLocalUploadParams,
} from '../../lib/cloudinary';
import { AppError } from '../../lib/errors';
import { parse } from '../../lib/validate';
import { lecturerIdOf, requireLecturer } from '../../middleware/auth';
import { uploadLimiter } from '../../middleware/rateLimit';

const SignatureBody = z.object({ kind: z.enum(['avatar', 'slide']) });

const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: MAX_IMAGE_BYTES },
});

function requestBaseUrl(req: { protocol: string; get(name: string): string | undefined }): string {
  const host = req.get('host');
  return host ? `${req.protocol}://${host}` : '';
}

export const uploadsRouter = Router();

/** Accepts signed multipart uploads when Cloudinary isn't configured. */
uploadsRouter.post('/local', (req, res, next) => {
  if (cloudinaryConfigured()) {
    return next(new AppError(404, 'NOT_FOUND', 'Local uploads are disabled when Cloudinary is configured'));
  }
  upload.single('file')(req, res, (err: unknown) => {
    if (err instanceof multer.MulterError && err.code === 'LIMIT_FILE_SIZE') {
      return next(new AppError(400, 'INVALID_IMAGE', 'Image is too large (max 5 MB)'));
    }
    if (err) return next(err);
    void (async () => {
      const body = (req.body ?? {}) as Record<string, unknown>;
      const signature = typeof body.signature === 'string' ? body.signature : '';
      const { kind, lecturerId } = verifyLocalUploadParams(body, signature);
      if (!req.file) throw new AppError(400, 'INVALID_IMAGE', 'Choose an image file to upload');
      const relativePath = await saveLocalUpload(req.file.buffer, kind, lecturerId);
      res.status(200).json({ secure_url: `${requestBaseUrl(req)}${relativePath}` });
    })().catch(next);
  });
});

uploadsRouter.use(requireLecturer);

/** Returns the fields the app sends to Cloudinary (or local upload endpoint) with the file. */
uploadsRouter.post('/signature', uploadLimiter, (req, res) => {
  const { kind } = parse(SignatureBody, req.body);
  res.json(createUploadSignature(kind, lecturerIdOf(req), requestBaseUrl(req)));
});
