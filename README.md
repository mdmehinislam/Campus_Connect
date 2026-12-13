# Campus Connect

Campus Connect is a Flutter application for BUBT students, Class Representatives
(CR), teachers, Program Coordinators and Super Admins. It runs on Android, iOS and
the web target retained in `web/`, and uses Firebase on the Spark (free) plan plus
Cloudflare Workers and R2.

## Main features

- Role-based dashboards: Student, CR, Teacher, Program Coordinator, Super Admin
- Course management and approval-based course enrollment
- Teacher-assigned course rosters and attendance
- Class routines, notices and community posts
- Assignments, submissions, review and feedback
- Grade Management: assessments, marks, weighted calculation, review and publishing
- Student results, notes, office hours, profile and administration
- R2-backed profile images and private file workflows

## Technology stack

- Flutter / Dart (`com.campusconnect.app`)
- Firebase Authentication and Cloud Firestore
- Firebase Cloud Messaging, Analytics and Crashlytics
- Cloudflare Worker `campus-connect-grade-api` for grade workflows
- Cloudflare R2 for file storage through the existing `campus-connect-api` Worker

**Billing constraint:** keep the Firebase project on the **Spark (free)** plan.
Do not add Firebase Cloud Functions or Firebase Storage deployments. Do not put
service-account credentials, Worker secrets, signing keystores or passwords in
this repository.

## Architecture overview

- `lib/features/` contains role dashboards and feature screens.
- `lib/providers/` holds authentication and campus-wide Firestore state.
- `lib/core/services/` contains Firebase, Firestore and Grade Worker clients.
- `lib/models/` contains data models and academic calculation helpers.
- `cloudflare/grade-worker/` contains the Grade Management Worker.
- `firestore.rules` and `firestore.indexes.json` are the Firestore security and
  index configuration.

## Prerequisites

- Flutter SDK and Dart
- Android SDK and a compatible JDK (the current Gradle setup uses JDK 17)
- Node.js and npm for the Cloudflare Worker
- Firebase CLI for rules/index deployment
- A Cloudflare account for Worker/R2 access
- For iOS: macOS with Xcode and CocoaPods

Check the local toolchain first:

```powershell
flutter doctor -v
```

## Flutter setup

From the project root:

```powershell
flutter pub get
flutter analyze --no-pub
flutter test
```

Run the app on a connected device or emulator:

```powershell
flutter run
```

## Android build

The Android package is `com.campusconnect.app`.

Required local configuration:

- `android/app/google-services.json` for the Firebase Android app
- `android/key.properties` plus the referenced keystore for release signing
  (use `key.properties.example` as the template; keep it out of source control)

Then:

```powershell
flutter build apk --release
```

`scripts/verify_and_build.ps1` runs Flutter doctor, dependency resolution,
analysis, Flutter tests, Grade Worker tests and then builds the release APK.

## iOS build

The iOS platform files are under `ios/`. Building requires a macOS machine with
Xcode and CocoaPods.

Required local configuration:

- `ios/Runner/GoogleService-Info.plist` for the Firebase iOS app
- A complete `ios/Runner.xcodeproj` / workspace with your development team and
  signing configuration

> **Current workspace status:** the `ios/` folder is incomplete. It contains
> `Runner` sources, `Podfile` and Flutter-generated files, but no
> `Runner.xcodeproj`. Restore or regenerate the standard Xcode project on macOS
> before attempting an archive. No iOS build has been validated on this
> Windows machine.

Once the project is complete and signed:

```bash
flutter build ios --release
flutter build ipa
```

## Firebase configuration

The configured Firebase project is `campusconnect-5b985`.

- Android client config: `android/app/google-services.json`
- iOS client config: `ios/Runner/GoogleService-Info.plist`
- Local project mapping: `.firebaserc` (template: `.firebaserc.example`)

Deploy Firestore rules and indexes only when intentionally changing them:

```powershell
firebase login
firebase use campusconnect-5b985
firebase deploy --only firestore:rules,firestore:indexes --project campusconnect-5b985
```

See `docs/FIREBASE_SETUP.md` for setup notes.

## Cloudflare Grade Worker

Worker source: `cloudflare/grade-worker/`.

Configuration in `wrangler.toml`:

- `FIREBASE_PROJECT_ID` = `campusconnect-5b985`
- `CORS_ORIGIN` = `*` (restrict this before a production web deployment)

Required Worker secrets:

- `FIREBASE_API_KEY`
- `FIREBASE_SERVICE_ACCOUNT_JSON`

The service account should have only the Firestore/Datastore permissions the
Worker needs. Never store its JSON key in this repository.

```powershell
cd .\cloudflare\grade-worker
npm ci
npm test
npx wrangler secret put FIREBASE_API_KEY
npx wrangler secret put FIREBASE_SERVICE_ACCOUNT_JSON
npx wrangler deploy
```

The Flutter `GradeApiService` uses the configured Worker URL. Override it only
when the deployed Worker URL changes:

```powershell
flutter build apk --release --dart-define=GRADE_API_BASE_URL=https://YOUR-WORKER.workers.dev
```

## Cloudflare R2

The Flutter client calls the existing R2 Worker at
`https://campus-connect-api.hridoysheikh253.workers.dev` for upload, download and
delete. The R2 Worker source is not included in this repository, so its
server-side authorization and bucket binding cannot be audited or rebuilt here.
Keep the existing deployed Worker and obtain/audit its source before changing it.

## Testing

Flutter:

```powershell
flutter analyze --no-pub
flutter test
```

Grade Worker:

```powershell
cd .\cloudflare\grade-worker
node --check src/index.js
node --test
```

Firestore Emulator security tests:

```powershell
cd .\test\firestore_rules
npm ci
npm test
```

The rules tests use the Firebase Emulator and do not touch production data.

## Repository structure

```text
lib/                  Flutter application source
assets/               Application images and icons
test/                 Flutter regression tests
android/              Android platform project
ios/                  iOS platform files (see iOS status above)
web/                  Flutter web assets
cloudflare/grade-worker/  Grade Management Worker
scripts/              Release verification script
docs/                 Project documentation
firebase.json         Firebase CLI configuration
firestore.rules       Firestore security rules
firestore.indexes.json Firestore indexes
storage.rules         Firebase Storage rules (Firebase Storage is not used on Spark)
pubspec.yaml          Flutter dependencies and assets
```

Additional documentation: `docs/START_HERE_BN.md`, `docs/RELEASE_CHECKLIST.md`
and `docs/TEST_PLAN.md`. Historical reports and legacy reference code are kept
outside the repository archive.
