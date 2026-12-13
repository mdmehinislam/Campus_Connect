# Android Release Checklist — Campus Connect

## Local source and build
- [ ] Extract the complete ZIP into a clean folder.
- [ ] Confirm Firebase project ID `campusconnect-5b985` and package `com.campusconnect.app`.
- [ ] Run `flutter doctor -v`.
- [ ] Run `flutter pub get`.
- [ ] Run `flutter analyze` with no errors.
- [ ] Run `flutter test` successfully.
- [ ] Run `flutter build apk --release` successfully.
- [ ] Install the APK on a physical Android device and test all five roles.

## Firebase
- [ ] Firebase remains on Spark; no billing upgrade.
- [ ] Email/Password authentication is enabled.
- [ ] Firestore rules deployed to `campusconnect-5b985`.
- [ ] Firestore indexes deployed.
- [ ] Firestore Emulator authorization tests pass.
- [ ] First Super Admin provisioned securely.
- [ ] Student cannot edit role, department or semester.
- [ ] Teacher cannot read/write unassigned course records.
- [ ] Program Coordinator cannot access another department's restricted records.
- [ ] Student sees only their own published results and approved academic records.

## Cloudflare Grade Worker
- [ ] `FIREBASE_PROJECT_ID` is `campusconnect-5b985` in `wrangler.toml`.
- [ ] `FIREBASE_API_KEY` set as a Worker secret.
- [ ] `FIREBASE_SERVICE_ACCOUNT_JSON` set as a Worker secret.
- [ ] Service account has least-privilege Firestore access.
- [ ] `npm ci` succeeds.
- [ ] `npm test` succeeds.
- [ ] `wrangler deploy` succeeds.
- [ ] `/health` returns success.
- [ ] Teacher assigned-course, enrollment, marks and grade workflow tested against real Firebase.
- [ ] Cross-role and cross-department requests are rejected.

## R2 and notifications
- [ ] Existing R2 Worker source obtained and audited (source is not included in this ZIP).
- [ ] Upload/download/delete authorization tested with real user tokens.
- [ ] Private files cannot be accessed by unauthorized users.
- [ ] FCM token refresh, foreground, background and notification-tap flows tested on device.
- [ ] Do not claim automatic server push until a trusted Spark-compatible sender is implemented and verified.

## Play Store release
- [ ] Privacy policy, terms and account deletion process reviewed.
- [ ] Release keystore created and backed up privately.
- [ ] `android/key.properties` configured locally and excluded from ZIP/source control.
- [ ] Release APK/AAB signed with the intended release key.
- [ ] App icon, splash screen, permissions and version number verified.
- [ ] No test credentials, service-account keys or debug secrets included.
