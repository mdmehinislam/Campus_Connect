# Firestore Emulator security tests

These tests verify the checked-in `firestore.rules` against the Firebase
Firestore Emulator. They cover notice department/audience access and attendance
course-ownership access.

```powershell
cd test\firestore_rules
npm ci
npm test
```

`npm test` runs `firebase emulators:exec` with the project's
`../../firebase.json`, so the Firestore Emulator must be available through the
Firebase CLI. Tests do not touch production Firebase data.
