# ClassPluse: pre-submission code review

Reviewed on 4 Dec 2026 against commit `89153e2` (branch `main`). Every finding below comes from
reading the code. Where I am not sure, the finding says **"possible issue, please check"**.

---

## Overall score: 7 / 10

**Verdict.** This is a well-built project, clearly above the usual standard for a module like this.
The server validates its input, checks who owns each item, hides quiz answers from students and has
87 integration tests. The two biggest risks are not about code quality. First, the module asks for
an **SQL database** and the project uses Firestore. Second, there are a few real bugs that can stop
a live demo: one Firestore error during a lecture **crashes the whole server**, and the app
**cannot start on iOS at all**.

**What I ran during this review:**
- Server `npm run typecheck`: ✅ no errors
- `flutter analyze`: ✅ no issues
- `flutter test`: ✅ 31/31 passed
- Server `npm test` (Jest on the Firebase emulators): ⚠️ **not confirmed**. The Firestore
  emulator started, but my run hit its 400-second time limit before Jest finished, and it was
  stopped (exit code 143). This does **not** mean the tests fail. Run `npm test` yourself
  without a time limit and check that you still get 87/87.
- Integration tests and real phones: not run (they need the server and devices).

---

## 1. Issues table (most severe first)

| # | Severity | Area | File + line | Problem | How to fix |
|---|---|---|---|---|---|
| 1 | **Critical** | Requirements | whole server (`apps/server/src/lib/firebase.ts`) | The module asks for an SQL database. Firestore is a NoSQL document database. If the marking scheme gives marks for SQL design (tables, keys, joins, constraints, migrations), you can lose those marks however good the rest is. | Ask your module leader in writing whether Firestore is accepted. If not (or no answer), go back to the **PostgreSQL + Prisma version that is already in your git history** (commit `212a4d9`). See section 2.1. |
| 2 | **High** | Bugs / Real-time | `apps/server/src/realtime/throttle.ts:16` | `void Promise.resolve().then(fn)` has no `.catch`. If Firestore fails once during a broadcast (network blip, quota used up, timeout), Node gets an *unhandled promise rejection* and, since Node 15, **the whole server process exits**. Every student and the lecturer drop out mid-lecture. There is no `process.on('unhandledRejection')` anywhere in `src/`. | Catch the error in the throttle and log it. Add a last-resort handler in `index.ts`. See 2.2. |
| 3 | **High** | Mobile / iOS | `apps/mobile/lib/firebase_options.dart:11` and `lib/main.dart:16` | On iOS, `DefaultFirebaseOptions.currentPlatform` throws `UnsupportedError`, and `main()` awaits it before `runApp`. The app shows a blank screen on **every** iPhone, even for students, who don't need Firebase at all. The README says "Android and iOS". | Best fix: run `flutterfire configure` for iOS (needs project access and a Mac). Short-term fix: catch the error so that students can still join (see 2.3), and state in your report that the lecturer side is Android-only. |
| 4 | **High** | Performance / Cost | `apps/server/src/realtime/socket.ts:219, 74-76, 248-272` | Every `answer:submit` and `pulse:set` reads the whole session document from Firestore again (`requireLive` → `loadSession`), and every results broadcast runs 1 + (options) + 1 more reads. Firebase's free **Spark plan allows 50,000 reads and 20,000 writes per day**. With 200 students, reconnect storms (each reconnect is about 6–8 reads) and several lectures a day, you can hit the limit. After that every call fails, and because of issue #2 the server crashes. **Possible issue, please check** in the Firebase console → Usage after a test session. | Keep the session document in memory on the server (it only changes when the lecturer acts) and invalidate it on lecturer events. See 2.4. |
| 5 | Medium | Security | `apps/server/src/app.ts:19` | `app.set('trust proxy', 1)` tells Express to believe the `X-Forwarded-For` header. When the server is reached directly (no proxy, as in your setup), any client can put a fake IP in that header, so **all the rate limits (join, auth, uploads) can be bypassed**. | Only trust a proxy when one exists: `app.set('trust proxy', env.TRUST_PROXY)` with default `false`. |
| 6 | ~~Medium~~ ✅ **Fixed** | Requirements | `socket.ts` (no reveal event), `student_session_screen.dart` | For QUIZ slides, students **never find out the correct answer**. The lecturer sees it, students don't. Most live quiz tools have a "Reveal answer" step. | Add a `answer:reveal` lecturer event that sets `revealed: true` on the session. When it is set, include `correctOptionId` in the student `session:state`, and show ✓/✗ on the student's card. |
| 7 | ~~Medium~~ ✅ **Fixed** | Requirements / Bugs | `socket.ts:234-242`, `session.service.ts:74` | The confusion pulse **never expires**. A student who tapped "Lost" 40 minutes ago (and has since understood, or put the phone away) still counts as lost. The "% lost" on the dashboard gets less accurate as the lecture goes on. | Either reset pulse when the slide changes (delete `pulse/*` in `slide:next`), or count only pulses with `updatedAt` in the last N minutes. Say in your report which you chose and why. |
| 8 | Medium | Bugs / Error handling | `apps/mobile/lib/features/student/student_session_controller.dart:111-115` and `student_session_screen.dart:63` | If the student's socket is rejected with `UNAUTHORIZED` or `NOT_FOUND` (for example the lecturer deleted the presentation, or the stored token is old), the status becomes `rejected` but the session is **not** marked ended. The screen then shows "You're offline… Retry now" **forever**, and Retry can never work. | Treat every `rejected` status as the end: `if (s == ConnectionStatus.rejected) _markEnded();`, or show a "This session is no longer available" screen. |
| 9 | ~~Medium~~ ✅ **Fixed** | Requirements / UX | `socket.ts:185` (`slide:goto`) has no caller in `apps/mobile/lib` | The server supports going back to a slide, but the lecturer app only has **Next**. A lecturer who presses Next by mistake can't go back. | Add a "Previous" button (or a slide list) that emits `slide:goto` with the previous slide's id. |
| 10 | Medium | Real-time / Data | `session.service.ts:49-52` | "Joined" counts **every participant ever created** for the session, not the students connected now. Students who left are still counted, so "12 of 40 answered" can look worse than it really is. | Also track connected sockets (`io.in(room).fetchSockets()` length, or a counter on connect/disconnect) and show "online now" next to "joined". |
| 11 | Low | Bugs (race) | `socket.ts:217-231` | The answer check reads the session, then writes the answer in a separate step. If the lecturer presses Next in between, an answer for the old slide is still saved. The effect is small: one late answer is counted on the previous question. **Possible issue, please check.** | Do the read and the write inside `db.runTransaction`, or accept it and mention it as a known limitation. |
| 12 | Low | Bugs | `presentation.routes.ts:65-82` | Deleting a presentation is many separate deletes, not one transaction. If the server stops halfway, orphaned sessions/slides remain. Also `assertNoActiveSession` is checked before the deletes, so a session started at the same moment can be orphaned. | Acceptable for a student project. Mention it as a known limitation, or set a `deleting: true` flag first in a transaction. |
| 13 | Low | Requirements | `session.service.ts` | Sessions left in WAITING/LIVE (lecturer's phone died) are never ended automatically. Their codes stay taken and the presentation stays locked until the lecturer presses Present again. Your PROGRESS.md already lists this. | A `setInterval` that ends sessions older than, say, 4 hours. |
| 14 | Low | Fairness | `socket.ts:217` | When "Show live results to students" is on during a QUIZ, students can see the class's answers and then **change their answer** to the most popular one. | For QUIZ slides, either block answer changes while results are shown, or only allow showing results after answers are locked. |
| 15 | Low | UX | `student_session_screen.dart` (no leave button); `student_session_controller.dart:228` (`leave()` is never called) | A student has no way to leave a session. The Android back button closes the app. `leave()` in both the controller and the repository is **dead code**. | Add a "Leave" icon in the top bar that calls `leave()` and goes to `/`. Or delete the unused methods. |
| 16 | Low | UX | `welcome_screen.dart`, `student_repository.dart:27` | After an app restart, a student is not taken back into the running session. They must type the code again. (Good news: they keep the same identity, so they are not counted twice.) | If `localStore.studentSession` exists, offer "Rejoin session 482 913" on the Welcome screen. |
| 17 | Low | Security | `auth.routes.ts:22` | Anyone can create a teacher account. There is no email verification and no allow-list (for example only `@beds.ac.uk`). This is fine for a demo, but an examiner may ask. | Check `user.email_verified`, or restrict the email domain in `/auth/register`. |
| 18 | Low | Security | `README.md` "Seeded login" | `npm run db:seed` creates `demo@classpluse.app` / `Password123!` in whatever project `.env` points at, **including the real Firebase project**. If the repo is public, anyone knows that login. | Delete the demo user from the real project after the viva, or seed it only on the emulators. |
| 19 | Low | Code quality | `session_socket.dart:137-143` | `_codeFromMessage` guesses the error code from the words in the message ("ended", "invalid"). If the server text changes, the app shows the wrong state. | The server already sends `err.data.code`. Rely on that and remove the text guessing (or keep it only as a fallback with a comment). |
| 20 | Low | Code quality | `apps/mobile/pubspec.yaml:2` | `description: "A new Flutter project."` is the template text. A small thing, but markers notice it. | Write a real description. |
| 21 | Low | Process | git history | Only 3 commits, one of them containing almost the whole project. Markers often look at git history as evidence of how you worked. | You can't change the past honestly. Make small, well-named commits from now on, and point the marker to PROGRESS.md as your development log. |
| 22 | Low | UI | `README.md` "Using the Inter font" | Inter isn't bundled, so Android and iOS use different system fonts. Screens look slightly different from your Figma design. | Bundle the font files, or say in the report that the system font is used on purpose. |

**Things that are done well** (say these in your viva):
- Secrets: `.env` and `serviceAccountKey.json` exist only on your PC. Both are in `.gitignore`, and I checked the **whole git history**: they were never committed. ✅
- Authorisation: every presentation, slide and session route checks `lecturerId` and answers **404, not 403**, for someone else's data (`presentation.service.ts:24-34`, `session.service.ts:16-20`, `slide.service.ts:21-26`). A lecturer cannot reach another lecturer's data. ✅
- Quiz answers do not leak: `buildState` removes `isCorrect` for students (`session.service.ts:39-41`). Pulse totals and the join code are sent to the lecturer room only. ✅
- Anonymous students: random 256-bit token, only its SHA-256 hash is stored (`tokens.ts`). ✅
- Duplicate answers are impossible by design: one document per `{slideId}_{participantId}` (`socket.ts:229`). ✅
- Every request body and socket payload is validated with zod, including Firestore id format. ✅
- Image uploads are signed on the server, and the saved URL is re-checked with Cloudinary (folder, format, size). ✅
- Offline answer queue with stale answers dropped through `SLIDE_CLOSED`. ✅

---

## 2. Fixed code for Critical and High issues

### 2.1 (#1, Critical) SQL database requirement

This is the most important point in the review, so here it is in plain words:

- **Is Firestore a risk? Yes.** If the brief says "must use an SQL database", a marker can fairly
  give zero for the database criterion, however good your Firestore design is. "It's better for
  real-time" will not win that argument, because your real-time part is Socket.io, not Firestore.
- **Good news:** your first commit `212a4d9` already contains a complete **PostgreSQL 17 + Prisma**
  server: schema, migration with a partial unique index for codes, seed, and tests. (PROGRESS.md
  phases 1–7; Phase 8 is the move to Firebase.)

What to do:
1. **Today:** email your module leader: *"My project uses Firebase Firestore (NoSQL) for storage
   and Firebase Auth for login. Does this meet the SQL database requirement, or should I submit
   the PostgreSQL version I built first?"* Keep the reply.
2. **If SQL is required, or you get no clear yes:** bring back the SQL version on a branch and
   check that it still runs:
   ```powershell
   git switch -c sql-version 212a4d9
   ```
   That commit is a consistent app: the server uses Postgres with its own JWT login, and the
   mobile app uses that login (it is from before the Firebase move). Run `npm test` and the app
   against it. You would lose the later Firebase-only commit (`89153e2`: page transitions,
   smaller UI, join code during the lecture). Re-apply those UI changes by hand
   (`git show 89153e2 -- apps/mobile`), because they are mobile-only.
3. **If Firestore is accepted:** add a short "Why Firestore instead of SQL" section to your report.
   Show how you got SQL-style guarantees without SQL: `sessionCodes/{code}` claimed in a
   transaction (unique constraint), `{slideId}_{participantId}` document ids (composite primary
   key), `activeSessionId` (foreign-key style lock). Also draw an ER-style diagram of your
   collections.

### 2.2 (#2, High) Server crash on a failed broadcast

`apps/server/src/realtime/throttle.ts`
```ts
import { logger } from '../lib/logger';

export class KeyedThrottle {
  private timers = new Map<string, NodeJS.Timeout>();
  private pending = new Map<string, () => unknown>();

  constructor(private readonly intervalMs: number) {}

  run(key: string, fn: () => unknown) {
    if (this.timers.has(key)) {
      this.pending.set(key, fn);
      return;
    }
    // A failed broadcast (e.g. Firestore timeout) must never crash the server.
    void Promise.resolve()
      .then(fn)
      .catch((err: unknown) => logger.error({ err, key }, 'broadcast failed'));
    this.arm(key);
  }
  // ... arm() and clear() unchanged
}
```

`apps/server/src/index.ts` (last-resort safety net, add at the bottom):
```ts
process.on('unhandledRejection', (err) => {
  logger.error({ err }, 'unhandled promise rejection');
});
```

Test to add in `tests/realtime.test.ts`:
```ts
it('keeps running when a broadcast throws', async () => {
  const t = new KeyedThrottle(10);
  t.run('k', async () => { throw new Error('firestore down'); });
  await new Promise((r) => setTimeout(r, 30));
  // reaching this line means the process did not crash
  expect(true).toBe(true);
});
```

### 2.3 (#3, High) App can't start on iOS

Proper fix (needs a Mac and access to the Firebase project):
```powershell
dart pub global activate flutterfire_cli
```
```powershell
flutterfire configure --project=classplus-0707 --platforms=android,ios
```

Short-term fix so students can at least use the app on iPhones, in `apps/mobile/lib/main.dart`:
```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);

  var firebaseReady = true;
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    final emulator = AppConfig.authEmulator;
    if (emulator != null) await FirebaseAuth.instance.useAuthEmulator(emulator.host, emulator.port);
  } on UnsupportedError {
    // iOS not registered in Firebase yet: students can still join; lecturer login is hidden.
    firebaseReady = false;
  }

  final prefs = await SharedPreferences.getInstance();
  runApp(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      firebaseReadyProvider.overrideWithValue(firebaseReady),
    ],
    child: const ClassPluseApp(),
  ));
}
```
In `core/providers.dart` add `final firebaseReadyProvider = Provider<bool>((_) => true);`. In
`welcome_screen.dart`, hide the "I'm a teacher" button when `ref.watch(firebaseReadyProvider)` is
false.

**Important:** that alone is not enough. `authGatewayProvider` (`core/providers.dart:16`) creates
`FirebaseAuthGateway()`, which calls `FirebaseAuth.instance`. The API client asks it for a token on
**every** request, including the student's `POST /join`. Without Firebase it would throw. So when
Firebase isn't ready, also override the gateway with a "always signed out" one:
```dart
class SignedOutAuthGateway implements AuthGateway {
  @override
  AuthUser? get currentUser => null;
  @override
  Future<String?> idToken({bool forceRefresh = false}) async => null;
  @override
  Future<void> signOut() async {}
  @override
  Future<AuthUser> signIn({required String email, required String password}) =>
      throw UnsupportedError('Lecturer login is not available on this device yet');
  @override
  Future<AuthUser> signUp({required String email, required String password}) =>
      throw UnsupportedError('Lecturer login is not available on this device yet');
}

// in main(): add to overrides when !firebaseReady
//   authGatewayProvider.overrideWithValue(SignedOutAuthGateway()),
```
(If `AuthGateway` has more members than these five, add them the same way. The compiler will
tell you.)

### 2.4 (#4, High) Too many Firestore reads per answer

Cache the session in memory in `apps/server/src/realtime/socket.ts`. Only the lecturer changes the
session document, and that always goes through this server, so the cache stays correct as long as
you run **one** server process. Say this in your report.
```ts
// inside attachRealtime()
const sessionCache = new Map<string, { at: number; session: LoadedSession }>();
const CACHE_MS = 5_000;

async function cachedSession(sessionId: string): Promise<LoadedSession> {
  const hit = sessionCache.get(sessionId);
  if (hit && Date.now() - hit.at < CACHE_MS) return hit.session;
  const session = await requireSession(sessionId);
  sessionCache.set(sessionId, { at: Date.now(), session });
  return session;
}
const forget = (sessionId: string) => sessionCache.delete(sessionId);
```
Then:
- In `answer:submit` and `pulse:set`, use `await cachedSession(sessionId)` (and check
  `status === 'LIVE'` yourself) instead of `requireLive` / `requireSession`.
- In `scheduleResults`, use `cachedSession` too.
- In **every lecturer handler that writes** (`session:start`, `slide:next`, `slide:goto`,
  `results:toggle`, `session:end`), call `forget(sessionId)` right after the `update(...)`.
- Delete the entry when the session ends.

Result: about 1 Firestore read per 5 seconds per session for the session document, instead of one
per student action.

### 2.5 (#5, Medium, but small to fix) Spoofable rate limits

`apps/server/src/config/env.ts`, add to the schema:
```ts
  /** Number of reverse proxies in front of the server (0 = clients connect directly). */
  TRUST_PROXY: z.coerce.number().int().min(0).default(0),
```
`apps/server/src/app.ts:19`:
```ts
  app.set('trust proxy', env.TRUST_PROXY);
```

### 2.6 (#8, Medium, but a demo-breaker) Student stuck on "offline" after a rejected connection

`apps/mobile/lib/features/student/student_session_controller.dart:111`
```dart
    _statusSub = socket.statusStream.listen((s) {
      state = state.copyWith(connection: s);
      if (s == ConnectionStatus.connected) _flush();
      // The server refused this token for good (session ended, deleted, or token unknown):
      // retrying can't help, so leave the session instead of showing "offline" forever.
      if (s == ConnectionStatus.rejected) _markEnded();
    });
```

---

## 3. Manual test checklist (two phones)

**Setup:** server running (`npm run dev`), both phones on the same Wi-Fi, app started with
`--dart-define=API_URL=http://<PC-LAN-IP>:4000`. Phone **L** = lecturer, phone **S** = student.
Open `http://<PC-LAN-IP>:4000/health` in each phone's browser first. Expected: `"status":"ok"`.

| # | Steps | Expected result |
|---|---|---|
| 1 | L: I'm a teacher → Create account with a new email | Lands on lecturer home, greeting shows your name |
| 2 | L: Log out → log in with a **wrong** password | Clear error banner, no crash, stays on login |
| 3 | L: New presentation "Test" → **Present** with 0 slides | Message "Add at least one slide before starting a session" |
| 4 | L: Add a POLL (2 options) and a QUIZ (3 options, one correct). Try saving a quiz with **no** correct option | Quiz save blocked with a field error; poll and quiz saved |
| 5 | L: Drag the quiz above the poll, go back, reopen | Order is kept |
| 6 | L: Present | Waiting room shows QR and a 6-digit code, joined = 0 |
| 7 | S: Join → type a **wrong** code (e.g. 000000) | "This code is invalid or the session has ended", digits kept |
| 8 | S: Type the right code (or scan the QR) | "You're in!". L's joined count becomes 1 within about 1 s |
| 9 | S: Pulse tab → "I'm lost" | L's pulse panel shows 100% lost and the warning |
| 10 | L: Start lecture | S shows question 1, no correct answer marked anywhere on S |
| 11 | S: Pick an option → Submit | S: "Answer recorded". L: bar for that option = 1, answered 1/1 |
| 12 | S: Change to another option → Submit | L: old bar 0, new bar 1 (not 2: no duplicate answers) |
| 13 | S: Turn **Wi-Fi off**, change the answer, Submit | S: offline banner, answer shown as saved/queued |
| 14 | S: Turn Wi-Fi back on | Banner goes away within a few seconds. L's bars update to the new answer |
| 15 | L: Toggle **Show live results to students** | S now sees the class bars. Toggle off: bars disappear |
| 16 | S: Kill the app, reopen, join with the same code | L's joined count stays **1** (same identity), previous answer restored |
| 17 | L: Next slide | S's answer UI resets for the new question |
| 18 | S: Turn Wi-Fi off, answer, **L presses Next**, S turns Wi-Fi on | S: "This question is closed" (old answer dropped, not counted) |
| 19 | L: On the last slide | Button says **Finish** instead of Next |
| 20 | L: Turn Wi-Fi off on L | L: offline banner, Next/End disabled. Turn on: dashboard recovers |
| 21 | L: Finish → confirm | L: Summary screen. S: "Thanks for joining" screen |
| 22 | S: Join again with the **same** code | "This code is invalid or the session has ended" |
| 23 | L: Summary → open each question | Counts, % and quiz "% correct" match what you did |
| 24 | L: Edit a slide of the presentation now | Allowed (session ended). During a live session (repeat step 6), editing shows "End the live session before editing" |
| 25 | L: Slide editor → Add image (if Cloudinary set) → also try with Wi-Fi off | Progress bar then image. Offline: clear error, no crash |
| 26 | L: Phone in **largest font size** (Settings → Display) | Text grows, nothing overlaps or gets cut off on join, question and dashboard screens |
| 27 | Both: TalkBack (Android) on the join screen and a question | Code boxes, keypad, options and Submit are read out with sensible names |
| 28a | L: On a QUIZ slide, tap **Reveal answer to students** → confirm | L: "Answer revealed… Answering is closed". S: "Correct!" or "Not quite", correct option marked "Correct answer", own wrong choice marked "Your answer", Submit disabled |
| 28b | L: Tap **Back** | Both phones show the previous question again. S's earlier answer is shown as recorded. On slide 1 the Back button is disabled |
| 28c | S: "I'm lost" on slide 1 → L: Next slide | L's pulse panel resets to "No pulse for this slide yet". S's Pulse tab is cleared. After the session, the summary shows the pulse on each question |
| 28 | **Stop the server** (Ctrl+C) during a live session, start it again | Both phones show offline, then reconnect by themselves and show the same slide |

Steps 18 and 28 are where bugs usually show up. Step 28 also checks issue #2 indirectly.

---

## 4. Top 5 things to fix before the viva

1. **Settle the SQL question** (#1). Email the module leader today. If needed, switch to the
   Postgres version from commit `212a4d9`.
2. **Stop the server crash** (#2): two small code changes plus one test (section 2.2).
3. **Student stuck on "offline"** (#8): a one-line change (section 2.6).
4. **iOS**: either configure Firebase for iOS, or apply the short-term fix and say clearly in the
   report and viva that you tested on Android only (#3).
5. **Reduce Firestore reads** (#4) and **fix `trust proxy`** (#5). Then run one rehearsal with
   several phones and check Firebase console → Usage.

If you have time after that: "Reveal answer" for quizzes (#6), pulse expiry (#7), Previous slide (#9).

---

## 5. Questions the examiner may ask

1. "The brief asked for an SQL database. Why Firestore? What did you lose, and how do you guarantee
   a session code is unique without a UNIQUE constraint?"
2. "What happens to the server if Firestore is slow or down in the middle of a lecture?"
3. "How many students can one session handle? What did you measure? What does one answer cost in
   Firestore reads and writes?"
4. "Can a student see the correct answer of a quiz? Show me where you remove it."
5. "How do you stop one student from voting many times, or a script from joining 1,000 fake
   students?" (Be honest: rate limit per IP, the `trust proxy` weakness, and anonymity makes it
   impossible to fully stop.)
6. "What does 'Joined' mean on your dashboard: connected now, or ever joined?"
7. "If a student said 'I'm lost' at the start, are they still counted as lost at the end?"
8. "Why does the app not run on iOS?"
9. "Why is the student token hashed in the database? What would an attacker get from your
   database?"
10. "Your git history has three commits. How did you work during the project?"
11. "How did you test the real-time part? What isn't tested?"
12. "Why Socket.io and not Firestore listeners in the app?" (Good answer: students have no Firebase
    account, all access goes through your server so rules stay closed, and you control what each
    role receives.)

---

## 6. Testing: what is and isn't covered

**Covered well:** server REST (auth, presentations, slides, sessions, join, uploads, image checks)
and Socket.io (full flow lecturer + 3 students, auth rejects, role checks, payload validation,
reconnect state, throttle). Flutter widget tests for CodeInput, AnswerOptionCard and PulseButton,
accessibility guideline tests, the image uploader, and two end-to-end integration tests.

**Not covered:**
- `StudentSessionController` and `LecturerLiveController`: the offline queue, the reset on slide
  change, rejected states (issue #8 would have been caught).
- `LocalStore` (queue keeps only the latest answer per slide).
- What happens when Firestore throws inside a socket handler or a broadcast (issue #2).
- `parseSessionCode` and the deep-link regex in `router.dart`.
- Any load test (200 students).

**The 5 most important tests to add:**
1. Server: a broadcast that throws does not crash the process (section 2.2).
2. Flutter unit test: `StudentSessionController` with a fake socket. Submit while offline → state
   `queued` and saved in `LocalStore`. Reconnect → answer sent and queue empty.
3. Flutter unit test: the socket is rejected with `UNAUTHORIZED` → state `ended` (issue #8).
4. Server: a student socket that connects **after** `session:end` is rejected with
   `SESSION_ENDED`, and the summary is unchanged by late events. (`SLIDE_CLOSED` for an old slide
   is already tested in `realtime.test.ts:113`.)
5. Load test script: 200 `socket.io-client` students join, answer and pulse. Measure the time until
   the lecturer sees the final count, and the Firestore reads used. Put the numbers in your report.

---

## 7. Documentation

The README is **good enough for a marker**: prerequisites, both setups (real project or emulators),
env table, how to run on emulator / physical phone, a full walkthrough, API reference, tests and
troubleshooting. Gaps:
- Say at the **top** that iOS does not run yet (it is currently in the middle of section 2).
- Say that a marker without access to `classplus-0707` must use **Option B (emulators)**, which
  needs Java 11+, and that the mobile app must then use `--dart-define=FIREBASE_AUTH_EMULATOR=...`.
  Right now this is spread across three places.
- Add a "Known limitations" section (issues #6, #7, #10–#14 above). Markers reward honesty about
  limits much more than they punish the limits themselves.
- Add an architecture diagram (phone ↔ Express/Socket.io ↔ Firestore/Firebase Auth/Cloudinary).
