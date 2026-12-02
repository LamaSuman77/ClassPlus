// Runs before each test file: point the server at the Firebase emulators (never the real project).
// `npm test` starts the emulators and sets the *_EMULATOR_HOST variables; `npm run test:jest`
// expects them to be running already on the default ports.
import 'dotenv/config';

process.env.NODE_ENV = 'test';
process.env.FIREBASE_PROJECT_ID = 'demo-classpluse';
process.env.GCLOUD_PROJECT = 'demo-classpluse';
process.env.FIRESTORE_EMULATOR_HOST ||= '127.0.0.1:8080';
process.env.FIREBASE_AUTH_EMULATOR_HOST ||= '127.0.0.1:9099';
process.env.FIREBASE_SERVICE_ACCOUNT = '';
// Not on Google Cloud: skip the metadata-server probe (only produces warnings).
process.env.METADATA_SERVER_DETECTION = 'none';
process.env.AUTH_RATE_LIMIT = '1000';
// Never talk to the real Cloudinary account from tests; fetch is mocked where needed.
process.env.CLOUDINARY_CLOUD_NAME = 'test-cloud';
process.env.CLOUDINARY_API_KEY = '123456789012345';
process.env.CLOUDINARY_API_SECRET = 'test-cloudinary-secret';
process.env.CLOUDINARY_FOLDER = 'classpluse';
