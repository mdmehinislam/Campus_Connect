# Firebase Project Setup — Spark Plan

1. Create/select the Firebase project and keep it on the **Spark (no-cost) plan**.
2. Add the Android app package `com.campusconnect.app` and place `google-services.json` at `android/app/google-services.json`.
3. Enable Email/Password in Firebase Authentication.
4. Create Cloud Firestore in production mode.
5. Install Firebase CLI, run `firebase login`, then `firebase use <project-id>`.
6. Deploy only Firestore rules and indexes:

   ```powershell
   firebase deploy --only firestore:rules,firestore:indexes
   ```

7. Enable Firebase Cloud Messaging and test notification permission on Android 13+.
8. Create the first Super Admin using the trusted local bootstrap script or the documented manual Firebase Console procedure. Never put service-account JSON in the repository or Flutter app.
9. Student registration is available in the app. Admins can also create Student accounts from Manage Users using a secondary Firebase client app. Teacher, CR and Program Coordinator accounts must be provisioned manually in Firebase Console while the project remains on Spark.

## Spark Plan limitations

- Cloud Functions cannot be deployed on Spark. Legacy Cloud Functions source is archived outside this repository, and the current client does not call those functions for student transfer or grade publishing.
- Cloud Storage for Firebase is not accessible on Spark. Notes, assignment attachment/submission and profile-image uploads must remain disabled or use a separately approved free storage provider. Do not upgrade billing to enable them.
- FCM token registration and in-app Firestore notices can be used without a Cloud Function trigger. Automatic server-sent push notifications need a trusted backend.

Do not deploy rules before reviewing the real department and semester names. The rules intentionally deny unrecognized roles and unauthorized academic writes.
