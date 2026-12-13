# Campus Connect — শুরু করার নির্দেশনা (Firebase Spark Free Plan)

এই project-এর Firebase project ID: **`campusconnect-5b985`**। Android package: **`com.campusconnect.app`**। Firebase Spark plan বজায় রাখবে; Blaze upgrade, Firebase Cloud Functions বা Firebase Storage deploy করবে না।

## ১) প্রয়োজনীয় সফটওয়্যার

- Flutter stable SDK
- Android SDK / Android Studio
- JDK 17 (project-এর Gradle/AGP/Kotlin version-এর সঙ্গে compatibility যাচাই করবে)
- Node.js এবং npm (Cloudflare Grade Worker test/deploy-এর জন্য)
- Firebase CLI এবং Wrangler CLI

## ২) Flutter project যাচাই

ZIP extract করে PowerShell-এ project root খুলে চালাও:

```powershell
flutter doctor -v
flutter pub get
flutter analyze
flutter test
```

`flutter analyze` বা `flutter test` error দিলে APK build-এর আগে error ঠিক করতে হবে।

## ৩) Firebase configuration

- Firebase Console-এ `campusconnect-5b985` project খুলবে।
- Authentication-এ Email/Password enable করবে।
- Cloud Firestore তৈরি/চালু রাখবে।
- Android app package `com.campusconnect.app` নিশ্চিত করবে।
- Included `android/app/google-services.json` ওই Firebase Android app-এর সঙ্গে মিলিয়ে নেবে।

Firestore rules ও indexes deploy:

```powershell
firebase login
firebase use campusconnect-5b985
firebase deploy --only firestore:rules,firestore:indexes --project campusconnect-5b985
```

প্রথম Super Admin account নিরাপদভাবে provision করতে হবে। কোনো Flutter client থেকে নিজের role পরিবর্তনের সুযোগ দেওয়া যাবে না।

## ৪) Cloudflare Grade Worker

Worker folder:

```powershell
cd .\cloudflare\grade-worker
npm ci
npm test
npx wrangler login
npx wrangler secret put FIREBASE_API_KEY
npx wrangler secret put FIREBASE_SERVICE_ACCOUNT_JSON
npx wrangler deploy
```

`FIREBASE_PROJECT_ID=campusconnect-5b985` `wrangler.toml`-এ আছে। `FIREBASE_API_KEY` ও `FIREBASE_SERVICE_ACCOUNT_JSON` Cloudflare secrets হিসেবে দিতে হবে। Service-account JSON কখনো project folder, Flutter app, GitHub বা ZIP-এ রাখবে না।

Deploy শেষে Worker URL যদি Flutter-এর default URL থেকে আলাদা হয়, project root থেকে build/run করার সময় নিজের Worker URL দেবে:

```powershell
flutter run --dart-define=GRADE_API_BASE_URL=https://YOUR-WORKER.workers.dev
```

## ৫) Cloudflare R2

Flutter app-এর R2 endpoint:

`https://campus-connect-api.hridoysheikh253.workers.dev`

Upload/download/delete-এর Worker source ZIP-এ নেই। তাই এই ZIP থেকে R2 Worker rebuild বা server-side security verify করা সম্ভব নয়। Existing deployed Worker-এর source সংগ্রহ না করা পর্যন্ত সেটি অকারণে redeploy করবে না।

## ৬) Android APK build

Project root-এ PowerShell খুলে সব check এবং release build একসাথে চালাতে পারো:

```powershell
.\scripts\verify_and_build.ps1
```

Script-টি Flutter doctor, pub get, analyze, Flutter tests, Grade Worker tests চালিয়ে শেষে release APK build করবে। চাইলে সব check pass করার পরে আলাদাভাবে `flutter build apk --release` চালাতে পারো।

APK পাওয়া যাবে:

`build\app\outputs\flutter-apk\app-release.apk`

Google Play release-এর জন্য নিজের private keystore configure করতে হবে। `android/key.properties.example` template হিসেবে ব্যবহার করবে; keystore ও password ZIP/GitHub-এ দেবে না।

## ৭) গুরুত্বপূর্ণ সীমাবদ্ধতা

- Firebase Spark plan-এ Cloud Functions ও Firebase Storage deploy করা হবে না।
- Automatic server-triggered FCM push এই project-এ সম্পূর্ণ configured নয়; foreground/background/tap handling আলাদাভাবে device-এ verify করতে হবে।
- Assignment submission marks Grade Management-এর weighted calculation-এ automatic merge করা নেই।
- R2 Worker source ZIP-এ অনুপস্থিত।
- Flutter SDK/Android SDK/Firebase credentials ছাড়া build ও live integration test দাবি করা যাবে না।
