# Campus Connect Test Plan — Spark Plan

| Area | Test | Expected result |
|---|---|---|
| Registration | Register with email/password | Auth account and Student profile created |
| Authorization | Try to set own role to Teacher/Super Admin | Firestore denies update |
| Admin Student creation | Super Admin creates Student using Manage Users | Secondary Firebase Auth creates account; Student profile saved |
| Admin Student creation | Program Coordinator creates Student | New profile belongs to the administrator's department |
| Privileged accounts | Create Teacher/CR/Program Coordinator | Provision manually through trusted Firebase Console workflow; never client-promoted |
| Student transfer | Super Admin transfers Student/CR | Profile updated and audit event created |
| Student transfer | Teacher/Dept Admin attempts transfer | Firestore denies update |
| Attendance | Teacher loads department roster and saves | One attendance record per student; students read own records |
| Results | Teacher publishes valid grade in own department | Firestore Rules allow and target student can read result |
| Results | Teacher publishes another department's grade or invalid grade | Firestore Rules deny write |
| Storage | Attempt Firebase Storage upload on Spark | Feature is marked unavailable; no billing upgrade prompt or false success |
| Community | User edits another user's post/comment | Rules deny |
| Notices | Faculty posts department notice | Authorized department users can read notice |
| Notifications | User logs in and refreshes token | Token stored; app can show in-app notices; no claim of automatic server push |
