# ClassPluse

Live classroom feedback: lecturers run poll/quiz slides, students join from their phones with a
6-digit code or QR scan (no account), answer, and send an anonymous "I'm following" / "I'm lost"
pulse. The lecturer sees class totals update live.

```
apps/server/         Node.js + Express + TypeScript + Socket.io, Firebase Admin SDK (Auth + Firestore)
apps/mobile/         Flutter app (Android + iOS): lecturer and student in one app, Firebase Auth sign-in
PROGRESS.md          build log and decisions
```

**How the pieces fit:** teachers sign up and log in with **Firebase Auth** in the app. The app
sends the Firebase ID token to our server, which checks it with the Admin SDK and keeps all data
in **Firestore** (project `classplus-0707`). Live results go over **Socket.io**, images to
**Cloudinary**. Students never sign in. Everything fits Firebase's free Spark plan (no Cloud
Functions or Cloud Storage).

## Prerequisites
- Node.js 20+ (tested on 24)
- Java 11+ (only for the local Firebase emulators, used by the tests)
- Flutter stable (tested on 3.47) with an Android emulator / device, or Xcode for iOS
- Access to the Firebase project `classplus-0707` for the real database (ask the project owner
  to add you in the Firebase console), **or** just the local emulators

## 1. Server

```bash
cd apps/server
npm install
cp .env.example .env
```

Then choose where the data lives:

**Option A: the real Firebase project**
1. Firebase console → ⚙ Project settings → **Service accounts** → **Generate new private key**.
2. Save the downloaded file as `apps/server/serviceAccountKey.json`. Git ignores that name.
   **Never commit or share it**: it gives full access to the project.
3. In the console, check **Authentication → Sign-in method → Email/Password** is enabled.

**Option B: local emulators (no Firebase account needed)**
In `.env`, uncomment `FIRESTORE_EMULATOR_HOST` and `FIREBASE_AUTH_EMULATOR_HOST`, then in a
separate terminal:
```bash
npm run emulators         # Auth on 9099, Firestore on 8080, emulator UI on http://localhost:4040
```
Emulator data is wiped when you stop them.

Then:
```bash
npm run db:seed           # demo teacher + presentation (safe to re-run)
npm run dev               # http://localhost:4000 (listens on all interfaces)
```
Check: `curl http://localhost:4000/health` → `{"status":"ok","db":"up",...}`

Seeded login: **`demo@classpluse.app` / `Password123!`** with the presentation
"POP Lecture 4: Loops" (a poll and a quiz).

### Environment variables (`apps/server/.env`)
| Variable | Purpose |
|---|---|
| `PORT` | HTTP + Socket.io port (default 4000) |
| `FIREBASE_PROJECT_ID` | Firebase project (default `classplus-0707`) |
| `FIREBASE_SERVICE_ACCOUNT` | Path to the service-account key JSON (real project) |
| `FIRESTORE_EMULATOR_HOST` / `FIREBASE_AUTH_EMULATOR_HOST` | Use the local emulators instead (e.g. `127.0.0.1:8080` / `127.0.0.1:9099`) |
| `AUTH_RATE_LIMIT` | Max profile-creation requests per IP per 15 min (default 20) |
| `JOIN_RATE_LIMIT` | Max `POST /join` per IP per minute (default 120) |
| `BROADCAST_THROTTLE_MS` | Min ms between live result/pulse broadcasts (default 300) |
| `CORS_ORIGIN` | `*` or comma-separated origins |
| `LOG_LEVEL` | pino level |
| `CLOUDINARY_CLOUD_NAME` / `_API_KEY` / `_API_SECRET` | From your Cloudinary dashboard; needed for image uploads (everything else works without them) |
| `CLOUDINARY_FOLDER` | Top folder for uploads (default `classpluse`) |

### Image uploads (optional)
Slide images and lecturer avatars use Cloudinary signed uploads. Create a free account at
cloudinary.com and copy the cloud name, API key and API secret from the dashboard into `.env`.
Without them, the "Add image" and profile photo actions show "Image uploads are not set up".
Keep the API secret private; it stays on the server.

### Server scripts
| Command | What it does |
|---|---|
| `npm run dev` | Start with auto-reload |
| `npm test` | Starts the Auth + Firestore emulators, runs Jest (REST + Socket.io integration), stops them. Never touches the real project |
| `npm run test:jest` | Jest only, when the emulators are already running (`npm run emulators`) |
| `npm run emulators` | Local Auth + Firestore emulators |
| `npm run db:seed` | Demo teacher and presentation, in whatever `.env` points at |
| `npm run typecheck` / `npm run build` | Type-check / compile to `dist/` |

### Data model (Firestore)
| Collection | Holds |
|---|---|
| `teachers/{uid}` | `name, email, role: "teacher", avatarUrl, createdAt` (uid = Firebase Auth user; same shape as the team's original backend) |
| `presentations/{id}` | `lecturerId, title, slideCount, activeSessionId, createdAt, updatedAt` |
| `slides/{id}` | `presentationId, lecturerId, order, type, question, imageUrl, options: [{ id, label, isCorrect }]` |
| `sessions/{id}` | `presentationId, lecturerId, code, status, currentSlideId, showResultsToStudents, revealedSlideIds, slides` (copy of the slides at start), `startedAt, endedAt` |
| `sessions/{id}/responses/{slideId}_{participantId}` | `slideId, optionId, participantId`: one answer per student per question |
| `sessions/{id}/pulse/{round}_{participantId}` | `round, participantId, state: FOLLOWING \| LOST`. `round` is the slide on screen when the pulse was sent (`waiting` before the first slide), so the pulse starts fresh on each slide |
| `sessionCodes/{code}` | `sessionId`: keeps codes unique among sessions that haven't ended |
| `participants/{sha256(token)}` | `sessionId, participantId, joinedAt`: anonymous, no personal data |

Only the server reads and writes Firestore (Admin SDK). [`firestore.rules`](apps/server/firestore.rules)
blocks direct client access, except a teacher reading their own profile. No composite indexes
are needed.

## 2. Mobile app
```bash
cd apps/mobile
flutter pub get
flutter run                                  # Android emulator: talks to http://10.0.2.2:4000
```

The app finds the server at:
- **Android emulator:** `http://10.0.2.2:4000` (the host machine) by default
- **iOS simulator:** `http://localhost:4000` by default
- **Physical phones:** pass your computer's LAN IP, with the phone on the same Wi-Fi:
  ```bash
  flutter run --dart-define=API_URL=http://192.168.1.20:4000
  ```
  (Windows may ask to allow Node.js through the firewall the first time.)
  Over USB on Android, `adb reverse tcp:4000 tcp:4000` with `API_URL=http://localhost:4000` also works.

Debug builds allow plain HTTP for local development; release builds need an HTTPS server.

**Firebase in the app:** sign-in uses the team's project `classplus-0707`
([`lib/firebase_options.dart`](apps/mobile/lib/firebase_options.dart); Android app id
`com.classplus.app`). If the server runs on the emulators, point the app at the Auth emulator too:
```bash
flutter run --dart-define=FIREBASE_AUTH_EMULATOR=10.0.2.2:9099      # Android emulator
flutter run --dart-define=FIREBASE_AUTH_EMULATOR=localhost:9099     # USB phone after: adb reverse tcp:9099 tcp:9099
```
**iOS:** not registered in Firebase yet. Someone with access to the project runs, on a Mac:
```bash
dart pub global activate flutterfire_cli
flutterfire configure --project=classplus-0707 --platforms=android,ios
```
This adds the iOS app to `firebase_options.dart`. Until then, the app can't start on iOS.

### Try a full session (one lecturer + two students)
1. Start the server (above).
2. Lecturer device: **I'm a teacher** → log in with the demo account (or **Create account**) →
   open "POP Lecture 4: Loops" → **Present**. The waiting room shows the QR code and the code.
3. Each student device: **Join a session** → type the code (or **Scan QR code**). They see
   "You're in!" and the lecturer's joined count goes up.
4. Lecturer: **Start lecture**. Students answer; bars and the answered count update live.
   Students can switch to the **Pulse** tab any time; the lecturer's confusion pulse panel updates.
5. Toggle **Show live results to students** to share the totals. **Next slide**, then **Finish**
   to see the summary. Students land on "Thanks for joining".

Deep links: the QR encodes `classpluse://join/<code>`. To test without a camera on Android:
```bash
adb shell am start -a android.intent.action.VIEW -d "classpluse://join/123456"
```

### Mobile tests
```bash
flutter analyze
flutter test                                    # widget + accessibility-guideline tests
```
Integration tests need the server running **on the emulators** (`npm run emulators`, emulator
lines enabled in `.env`, `npm run db:seed`, `npm run dev`). Run each file on its own:
```bash
flutter test integration_test/student_flow_test.dart  -d flutter-tester   # no phone/emulator needed
flutter test integration_test/lecturer_flow_test.dart -d flutter-tester
```
- **student_flow_test:** signs in as the demo teacher, starts a session, then drives the student
  UI: wrong code → error banner → real code → waiting room → answer (the lecturer receives it) →
  change answer → pulse → session ended, and checks the summary.
- **lecturer_flow_test:** drives the lecturer UI (login → Present → waiting room with QR and code
  → start) while two simulated students join, answer and send a pulse. It checks the live counts,
  bars, pulse panel, the results toggle, the next slide, Finish and the summary.
- The `flutter-tester` device runs the real app code and real HTTP/Socket.io traffic. Firebase
  Auth goes through its REST API to the Auth emulator (the plugin needs a real device), and the
  phone's storage plugin is replaced by an in-memory store.

### Screenshots without a device
`flutter test tool/screens_test.dart --update-goldens` renders 15 key screens with sample data to
`apps/mobile/build/screenshots/`. The current set is in [`docs/screenshots/`](docs/screenshots/).

### Using the Inter font
The theme asks for Inter and falls back to the system font. To bundle Inter, download the
TTF files from Google Fonts (OFL licence) into `apps/mobile/assets/fonts/` and add to `pubspec.yaml`:
```yaml
flutter:
  fonts:
    - family: Inter
      fonts:
        - asset: assets/fonts/Inter-Regular.ttf
        - asset: assets/fonts/Inter-Medium.ttf
          weight: 500
        - asset: assets/fonts/Inter-SemiBold.ttf
          weight: 600
        - asset: assets/fonts/Inter-Bold.ttf
          weight: 700
```

## 3. API reference

### REST (prefix `/api/v1`)
Lecturer routes need `Authorization: Bearer <Firebase ID token>`. Sign-up and login happen in
Firebase Auth; the server only creates and reads the teacher profile.

| Method & path | Body | Notes |
|---|---|---|
| `POST /auth/register` | `{ name }` | Creates `teachers/{uid}` for the signed-in Firebase account and sets the `role: teacher` claim. → `201 { lecturer }` (`200` if it already existed) |
| `GET /auth/me` | | → `{ lecturer }`; `403 PROFILE_REQUIRED` if the account has no teacher profile yet |
| `PATCH /auth/me` | `{ name?, avatarUrl? }` | `avatarUrl` from a signed upload, or `null` to remove |
| `POST /uploads/signature` | `{ kind: avatar\|slide }` | → `{ uploadUrl, apiKey, signature, params, maxBytes }`; send `params`, `api_key`, `signature` and `file` to `uploadUrl` |
| `GET /presentations` | | → `[{ id, title, slideCount, createdAt, updatedAt }]` |
| `POST /presentations` | `{ title }` | → presentation with `slides` |
| `GET/PATCH/DELETE /presentations/:id` | PATCH: `{ title }` | DELETE also removes its slides and past sessions |
| `POST /presentations/:id/slides` | `{ type: POLL\|QUIZ, question, imageUrl?, options: [{ label, isCorrect? }] }` | 2–6 options; quiz has exactly one correct; `imageUrl` must come from a signed upload |
| `PATCH /slides/:id` | any of the above; options may carry `id` to keep them | |
| `DELETE /slides/:id` | | |
| `PATCH /presentations/:id/slides/reorder` | `{ slideIds: [...] }` | every slide exactly once |
| `POST /sessions` | `{ presentationId }` | → `{ sessionId, code, status, resumed }` |
| `GET /sessions/:id` | | lecturer state incl. `code`, `participants` |
| `GET /sessions/:id/summary` | | per-question counts, %, % correct and pulse; top-level `pulse` is the slide shown at the end |
| `POST /join` | `{ code, participantToken? }` | no auth; → `{ participantToken, sessionId }`; 404 for invalid/ended codes |

Errors always look like `{ "error": { "code": "VALIDATION_ERROR", "message": "...", "details": [...] } }`.

### Socket.io
Connect to the server URL with `auth: { token, sessionId }` (lecturer; `token` is a Firebase ID
token) or `auth: { participantToken }` (student). Each client event takes an ack callback that
receives `{ ok: true, ... }` or `{ ok: false, error: { code, message } }`.

| Direction | Event | Payload |
|---|---|---|
| lecturer → server | `session:start`, `slide:next`, `slide:prev`, `answer:reveal`, `session:end` | none (`answer:reveal`: quiz slides only; shows students the correct answer and closes answering for that slide) |
| lecturer → server | `slide:goto` / `results:toggle` | `{ slideId }` / `{ show }` |
| student → server | `answer:submit` / `pulse:set` | `{ slideId, optionId }` / `{ state: FOLLOWING\|LOST }` |
| server → room | `session:state` | `{ status, currentSlide: { ..., revealed, correctOptionId? }, showResultsToStudents, totalSlides, presentationTitle, ... }` (`correctOptionId` only after a reveal; lecturers also get `isFirstSlide`, `isLastSlide`) |
| server → room | `participants:count` | `{ count }` |
| server → lecturer (+ students if results shown) | `results:update` | `{ slideId, counts: [{ optionId, count }], answered, participants }` |
| server → lecturer | `pulse:update` | `{ following, lost, total }` for the slide on screen |
| server → student | `me:state` | `{ answer, pulse }` (after reconnect) |
| server → room | `session:ended` | `{ sessionId }` |

## Troubleshooting
- **Server stops with "Firebase is not configured"**: set `FIREBASE_SERVICE_ACCOUNT` to your key
  file, or enable the two emulator lines in `.env` and run `npm run emulators`.
- **`npm test` can't start the emulators**: install Java 11+ and check ports 8080 and 9099 are free.
- **Login works but the app says "Finish creating your teacher profile"**: the Firebase account
  exists but the server couldn't create `teachers/{uid}`; signing up again with the same email
  and password finishes it.
- **Android emulator won't start ("Insufficient RAM")**: close other apps, or start it with
  less memory: `emulator -avd <name> -memory 2048`. If it crashes on start, try `-gpu swiftshader_indirect`.
- **App shows "Can't reach the server"**: check the server is running and the URL fits your device
  (see above). On a phone, `http://<LAN-IP>:4000/health` should open in its browser.

  You can immediately log in as Main Admin (admin@classpluse.app / Admin123!), Teacher (demo@classpluse.app / Password123!

https://github.com/LamaSuman77/ClassPlus/releases/download/v1.0.0/app-release.apk
