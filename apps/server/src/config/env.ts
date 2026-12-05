import 'dotenv/config';
import { z } from 'zod';

const EnvSchema = z.object({
  NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
  PORT: z.coerce.number().int().positive().default(4000),
  LOG_LEVEL: z.enum(['fatal', 'error', 'warn', 'info', 'debug', 'trace', 'silent']).default('info'),
  CORS_ORIGIN: z.string().default('*'),
  /** Firebase project (Auth + Firestore). */
  FIREBASE_PROJECT_ID: z.string().min(1).default('classplus-0707'),
  /**
   * Path to the service-account key JSON (Firebase console > Project settings > Service accounts).
   * Not needed when FIRESTORE_EMULATOR_HOST / FIREBASE_AUTH_EMULATOR_HOST point at the local emulators.
   */
  FIREBASE_SERVICE_ACCOUNT: z.string().default(''),
  FIRESTORE_EMULATOR_HOST: z.string().default(''),
  FIREBASE_AUTH_EMULATOR_HOST: z.string().default(''),
  /** Max profile-creation requests per IP per 15 minutes. */
  AUTH_RATE_LIMIT: z.coerce.number().int().positive().default(20),
  /** Max POST /join per IP per minute (classes often share one NAT IP). */
  JOIN_RATE_LIMIT: z.coerce.number().int().positive().default(120),
  /** Minimum ms between results/pulse broadcasts per session. */
  BROADCAST_THROTTLE_MS: z.coerce.number().int().min(0).default(300),
  CLOUDINARY_CLOUD_NAME: z.string().default(''),
  CLOUDINARY_API_KEY: z.string().default(''),
  CLOUDINARY_API_SECRET: z.string().default(''),
  CLOUDINARY_FOLDER: z.string().default('classpluse'),
  /** Optional email that is automatically granted main_admin access on sign-in. */
  MAIN_ADMIN_EMAIL: z.string().default(''),
});

export type Env = z.infer<typeof EnvSchema>;

function loadEnv(): Env {
  const parsed = EnvSchema.safeParse(process.env);
  if (!parsed.success) {
    const issues = parsed.error.issues.map((i) => `  - ${i.path.join('.')}: ${i.message}`).join('\n');
    throw new Error(`Invalid environment configuration:\n${issues}`);
  }
  return parsed.data;
}

export const env = loadEnv();
