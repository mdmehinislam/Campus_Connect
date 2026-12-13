# Program Coordinator role migration

The canonical role value is now `Program Coordinator`. Existing user profiles with `role: Department Admin` remain readable during rollout and can be migrated by a signed-in Super Admin from the Super Admin Dashboard.

## Safe rollout

1. Back up the Firestore `users` collection.
2. Deploy Firestore and Storage Rules: `firebase deploy --only firestore:rules,storage --project campusconnect-5b985`.
3. Deploy the updated Cloudflare Grade Worker from `cloudflare/grade-worker` using the existing Worker deployment workflow.
4. Build and install the updated Flutter app.
5. Sign in as Super Admin. The dashboard displays a migration action only while legacy `Department Admin` profiles exist.
6. Confirm **Migrate roles**. The app updates only the `role` field in small batches; department, UID, email, account credentials, and all academic records remain unchanged.
7. Verify the Program Coordinator count and sign in with one migrated account.

Historical audit log fields such as `actorRole: Department Admin` are intentionally retained as historical records.

The Firestore and Storage rules temporarily recognize both role strings to avoid locking out accounts during deployment. After migration and after all clients/workers are updated, legacy support can be removed in a later cleanup release.
