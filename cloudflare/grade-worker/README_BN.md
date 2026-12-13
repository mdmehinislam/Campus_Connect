# Campus Connect Grade API (Cloudflare Workers Free)

এই Worker Firebase Authentication-এর ID token যাচাই করে এবং service-account credentials দিয়ে Firestore-এ trusted server-side কাজ করে। Firebase Cloud Functions ব্যবহার করে না; তাই Grade Management-এর জন্য Firebase Blaze প্রয়োজন হয় না। Firestore-এর Spark quota অবশ্যই প্রযোজ্য থাকবে।

## 1. কী কী API আছে

- `GET /health` — Worker health check
- `POST /admin/create-user` — Super Admin Program Coordinator account তৈরি করতে পারে; Program Coordinator নিজের department-এ Teacher/CR account তৈরি করতে পারে; Firebase Auth + Firestore profile একই Worker flow-তে তৈরি হয়
- `GET /api/teacher/courses` — Teacher-এর assigned course; Admin-এর department courses; Super Admin-এর সব course
- `GET /api/courses/:courseId/roster` — শুধু approved enrollment-এর student roster
- `GET /api/courses/:courseId/assessments` — course assessments
- `POST /api/assessments` — assessment create
- `GET /api/assessments/:assessmentId/marks` — assessment marks
- `POST /api/marks/save` — individual student marks save/update
- `POST /api/workflow/submit` — weightage/marks validate করে server-side grade calculation এবং `submitted` status
- `POST /api/results/:resultId/start-review` — Admin review শুরু করে (`under_review`)
- `POST /api/results/:resultId/review` — approve অথবা return to draft
- `POST /api/results/publish` — approved course results publish
- `GET /api/admin/results` — Admin review queue
- `POST /api/admin/migrate-legacy-results` — Super Admin-এর পুরোনো `publishedAt`-সহ result-গুলোকে `published` status-এ migrate
- `GET /api/admin/grade-scale` — active grading scale
- `POST /api/admin/grade-scale` — Super Admin grading scale update
- `GET /api/student/results` — শুধু published result

## 2. Firestore collections

- `assessments/{assessmentId}` — assessment metadata, max marks, weightage, type, course, teacher
- `assessmentMarks/{assessmentId_studentUid}` — per-student marks/status/remarks
- `results/{courseId_studentUid}` — calculated course result and approval lifecycle
- `gradeSettings/default` — optional configurable grade scale; document না থাকলে default Bangladesh-style scale ব্যবহার হবে
- `auditLogs/{logId}` — assessment, marks, submission, review, approval, publication এবং scale-change events

`courseEnrollments` collection-এর existing deterministic ID (`courseId_studentUid`) এবং `status == approved` ব্যবহার করা হয়েছে। `courses/{courseId}.teacherUid`-এর existing assignment field-ই teacher authorization-এর source।

## 3. Firebase service account প্রস্তুত করা

1. Google Cloud Console-এ `campusconnect-5b985` project নির্বাচন করুন।
2. Firestore API এবং Identity Toolkit API enabled আছে নিশ্চিত করুন।
3. একটি dedicated service account তৈরি করুন, যেমন `campus-connect-grade-worker`।
4. ওই service account-কে শুধু **Cloud Datastore User** (`roles/datastore.user`) role দিন। Auth user administration-এর permission দেবেন না।
5. JSON key তৈরি করে নিজের PC-তে রাখুন। এই key কাউকে পাঠাবেন না, GitHub-এ commit করবেন না, ZIP-এর মধ্যে রাখবেন না।

Firebase Web API key `android/app/google-services.json`-এ আছে। এটি app config-এর public API key; service-account JSON-এর মতো private credential নয়।

## 4. Cloudflare Worker deploy

Cloudflare account-এ Free Workers plan ব্যবহার করুন। PowerShell-এ এই folder-এ যান:

```powershell
cd .\cloudflare\grade-worker
npm install
npx wrangler login
npx wrangler secret put FIREBASE_API_KEY
npx wrangler secret put FIREBASE_SERVICE_ACCOUNT_JSON
npx wrangler deploy
```

প্রতিটি `secret put` command prompt করলে value paste করে Enter দিন। `FIREBASE_SERVICE_ACCOUNT_JSON`-এর ক্ষেত্রে service-account JSON-এর সম্পূর্ণ content দিতে হবে। JSON file বা key কখনো project repository-তে রাখবেন না।

`wrangler.toml`-এ project ID আগে থেকেই `campusconnect-5b985` দেওয়া আছে। Deploy শেষে Wrangler যে `https://...workers.dev` URL দেখাবে সেটি সংরক্ষণ করুন।

## 5. Flutter app চালানো

Project root থেকে সরাসরি চালাতে পারবেন; Worker URL app configuration-এ default হিসেবে দেওয়া আছে:

```powershell
flutter run
```

Worker URL পরিবর্তন করলে তবেই `--dart-define=GRADE_API_BASE_URL=...` ব্যবহার করবেন।

## 6. পুরোনো result migrate করে Firestore rules/indexes deploy

নতুন app চালু করে Super Admin account দিয়ে **Grade & Result Management → Migrate Older Published Results** চাপুন। এতে শুধু `publishedAt` থাকা এবং workflow status না থাকা পুরোনো result-গুলোকে `published` করা হবে; marks/grade পরিবর্তন হবে না। এই migration শেষ হওয়ার পর Project root থেকে rules/indexes deploy করুন:

```powershell
firebase deploy --only firestore:rules,firestore:indexes
```

Rules update-এর পর Student app শুধু `status == published` result read করতে পারবে। Assessment/marks/results-এর client-side writes বন্ধ; writes Worker service account দিয়ে হয়।

## 7. Default grade scale

| Minimum percentage | Grade | Grade point |
|---:|:---:|---:|
| 80 | A+ | 4.00 |
| 75 | A | 3.75 |
| 70 | A- | 3.50 |
| 65 | B+ | 3.25 |
| 60 | B | 3.00 |
| 55 | B- | 2.75 |
| 50 | C+ | 2.50 |
| 45 | C | 2.25 |
| 40 | D | 2.00 |
| 0 | F | 0.00 |

Assessment weightage-এর যোগফল 100% না হলে submit হবে না। প্রতিটি approved student-এর প্রতিটি assessment-এ marks অথবা explicit Absent status থাকতে হবে; Incomplete/missing marks থাকলে submission আটকে যাবে। Percentage দুই decimal place-এ round করে grade নির্ধারণ হয়।

## Security notes

- Teacher শুধু `courses.teacherUid == Firebase UID` course grade করতে পারবে।
- Roster শুধু approved course enrollment থেকে আসে।
- Student-এর department/semester/course cohort Worker আবার যাচাই করে।
- Marks maximum marks-এর বেশি বা negative হলে reject হয়।
- Grade/grade point client থেকে নেওয়া হয় না; Worker calculate করে।
- Result ID deterministic, তাই একই course/student-এর duplicate result document তৈরি হয় না।
- Submission-এর পর marks lock হয়; Admin result Draft-এ ফেরত না দিলে edit করা যায় না।
- Student শুধু published results পায়।
- Service-account private key Cloudflare Secret-এ রাখতে হবে; Flutter app, Firestore documents, GitHub বা ZIP-এ নয়।

## Limitations / follow-up

এটি Worker + Flutter grade-management foundation। CSV import, PDF transcript, assignment submission auto-sync, historical result migration এবং published-result correction workflow এখনো আলাদা করে implement/test করতে হবে। Production deployment-এর আগে real Firebase project-এ end-to-end role test করা আবশ্যক।
