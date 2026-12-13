const fs = require('fs');
const path = require('path');
const { before, after, test } = require('node:test');
const assert = require('node:assert/strict');
const {
  initializeTestEnvironment,
} = require('@firebase/rules-unit-testing');
const {
  collection,
  doc,
  getDoc,
  getDocs,
  query,
  setDoc,
  where,
} = require('firebase/firestore');

let testEnv;

const notice = (id, department, audience, creatorRole) => ({
  title: id,
  content: 'Notice content',
  department,
  audience,
  creatorUid: 'creator-1',
  creatorRole,
  category: 'Academic',
  date: 'Today',
  isImportant: false,
  author: 'Author',
});

const attendance = (courseId, department, studentId, recordedBy, extra = {}) => ({
  courseId,
  courseCode: courseId === 'c1' ? 'CSE 101' : 'CSE 341',
  courseName: courseId === 'c1' ? 'One' : 'Two',
  department,
  semester: '6th Semester',
  date: '2026-12-13',
  studentUid: studentId,
  studentId,
  studentName: studentId,
  rollNumber: studentId,
  photoUrl: '',
  attendanceStatus: 'Present',
  isPresent: true,
  isCancelled: false,
  recordedBy,
  teacherName: recordedBy,
  timestamp: new Date(),
  ...extra,
});

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: 'campus-connect-rules-test',
    firestore: {
      rules: fs.readFileSync(
        path.resolve(__dirname, '..', '..', 'firestore.rules'),
        'utf8',
      ),
    },
  });

  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();

    const users = [
      ['student-cse', 'CSE', 'Student', 'S1'],
      ['student-bsc', 'BSc in CSE', 'Student', 'S2'],
      ['student-eee', 'EEE', 'Student', 'S3'],
      ['teacher-cse', 'CSE', 'Teacher', ''],
      ['teacher-eee', 'EEE', 'Teacher', ''],
      ['cr-cse', 'CSE', 'CR', 'S1'],
      ['cr-eee', 'EEE', 'CR', 'S3'],
      ['coord-cse', 'CSE', 'Program Coordinator', ''],
      ['coord-eee', 'EEE', 'Program Coordinator', ''],
      ['admin', 'All Departments', 'Super Admin', ''],
    ];

    for (const [uid, department, role, studentId] of users) {
      await setDoc(doc(db, 'users', uid), {
        role,
        department,
        semester: '6th Semester',
        studentId,
        name: uid,
      });
    }

    await setDoc(doc(db, 'courses', 'c1'), {
      code: 'CSE 101',
      title: 'One',
      department: 'CSE',
      semester: '6th Semester',
      teacherUid: 'teacher-cse',
    });
    await setDoc(doc(db, 'courses', 'c2'), {
      code: 'CSE 341',
      title: 'Two',
      department: 'EEE',
      semester: '6th Semester',
      teacherUid: 'teacher-eee',
    });

    await setDoc(
      doc(db, 'attendance', 'a1'),
      attendance('c1', 'CSE', 'S1', 'teacher-cse'),
    );
    await setDoc(
      doc(db, 'attendance', 'a2'),
      attendance('c2', 'EEE', 'S3', 'teacher-eee'),
    );

    // `notifications` is the collection the Flutter app uses for NoticeModel.
    const notices = [
      ['cr-cse', 'CSE', 'students_cr', 'CR'],
      ['cr-bsc', 'BSc in CSE', 'students_cr', 'CR'],
      ['cr-eee', 'EEE', 'students_cr', 'CR'],
      ['cr-all', 'All', 'students_cr', 'CR'],
      ['cr-all-lower', 'all', 'students_cr', 'CR'],
      ['teacher-cse', 'CSE', 'students_cr_teachers', 'Teacher'],
      ['admin-only', 'CSE', 'teachers_admins', 'Program Coordinator'],
    ];
    for (const [id, department, audience, creatorRole] of notices) {
      await setDoc(
        doc(db, 'notifications', id),
        notice(id, department, audience, creatorRole),
      );
    }
  });
});

after(async () => {
  await testEnv?.cleanup();
});

const as = (uid) => testEnv.authenticatedContext(uid).firestore();

test('same-department notice access is allowed', async () => {
  await assert.doesNotReject(getDoc(doc(as('student-cse'), 'notifications', 'cr-cse')));
});

test('cross-department notice access is denied', async () => {
  await assert.rejects(getDoc(doc(as('student-cse'), 'notifications', 'cr-eee')));
  await assert.rejects(getDoc(doc(as('student-eee'), 'notifications', 'cr-cse')));
});

test('CSE and BSc in CSE notice access is equivalent in both directions', async () => {
  await assert.doesNotReject(getDoc(doc(as('student-bsc'), 'notifications', 'cr-cse')));
  await assert.doesNotReject(getDoc(doc(as('student-cse'), 'notifications', 'cr-bsc')));

  const cseQuery = query(
    collection(as('student-bsc'), 'notifications'),
    where('audience', 'in', ['students_cr', 'students_cr_teachers', 'everyone']),
    where('department', 'in', ['CSE', 'BSc in CSE', 'cse', 'bsc in cse', 'All', 'all', 'ALL']),
  );
  const ids = (await getDocs(cseQuery)).docs.map((d) => d.id);
  assert.ok(ids.includes('cr-cse'));
  assert.ok(ids.includes('cr-bsc'));
  assert.ok(ids.includes('cr-all'));
  assert.ok(ids.includes('cr-all-lower'));
  assert.ok(!ids.includes('cr-eee'));
});

test('audience and role restrictions are unchanged', async () => {
  // CR-only notice is not visible to a Teacher.
  await assert.rejects(getDoc(doc(as('teacher-cse'), 'notifications', 'cr-cse')));

  // Teacher notice is visible to Student, CR and Teacher.
  await assert.doesNotReject(getDoc(doc(as('student-cse'), 'notifications', 'teacher-cse')));
  await assert.doesNotReject(getDoc(doc(as('cr-cse'), 'notifications', 'teacher-cse')));
  await assert.doesNotReject(getDoc(doc(as('teacher-cse'), 'notifications', 'teacher-cse')));

  // Admin-only notice: allowed to Teacher/Coordinator/Super Admin, denied to
  // Student/CR, and still department-scoped for non-Super-Admins.
  await assert.doesNotReject(getDoc(doc(as('teacher-cse'), 'notifications', 'admin-only')));
  await assert.doesNotReject(getDoc(doc(as('coord-cse'), 'notifications', 'admin-only')));
  await assert.doesNotReject(getDoc(doc(as('admin'), 'notifications', 'admin-only')));
  await assert.rejects(getDoc(doc(as('student-cse'), 'notifications', 'admin-only')));
  await assert.rejects(getDoc(doc(as('cr-cse'), 'notifications', 'admin-only')));
  await assert.rejects(getDoc(doc(as('coord-eee'), 'notifications', 'admin-only')));
});

test('All department keeps existing scope semantics', async () => {
  await assert.doesNotReject(getDoc(doc(as('student-eee'), 'notifications', 'cr-all')));
  await assert.doesNotReject(getDoc(doc(as('student-eee'), 'notifications', 'cr-all-lower')));
  // Teacher cannot read a CR-only notice even when department is All.
  await assert.rejects(getDoc(doc(as('teacher-cse'), 'notifications', 'cr-all')));
});

test('assigned Teacher can read and query own course attendance', async () => {
  await assert.doesNotReject(getDoc(doc(as('teacher-cse'), 'attendance', 'a1')));

  const ownQuery = query(
    collection(as('teacher-cse'), 'attendance'),
    where('courseId', '==', 'c1'),
  );
  const ids = (await getDocs(ownQuery)).docs.map((d) => d.id);
  assert.deepEqual(ids.sort(), ['a1']);
});

test('unassigned Teacher cannot read or query another Teacher attendance', async () => {
  await assert.rejects(getDoc(doc(as('teacher-cse'), 'attendance', 'a2')));

  const otherQuery = query(
    collection(as('teacher-cse'), 'attendance'),
    where('courseId', '==', 'c2'),
  );
  await assert.rejects(getDocs(otherQuery));

  // The old department-wide query must no longer be allowed.
  const departmentQuery = query(
    collection(as('teacher-cse'), 'attendance'),
    where('department', '==', 'CSE'),
  );
  await assert.rejects(getDocs(departmentQuery));
});

test('Students can read only their own attendance', async () => {
  await assert.doesNotReject(getDoc(doc(as('student-cse'), 'attendance', 'a1')));
  await assert.rejects(getDoc(doc(as('student-cse'), 'attendance', 'a2')));

  await assert.doesNotReject(
    getDocs(query(collection(as('student-cse'), 'attendance'), where('studentId', '==', 'S1'))),
  );
  await assert.rejects(
    getDocs(query(collection(as('student-cse'), 'attendance'), where('studentId', '==', 'S3'))),
  );
});

test('Coordinator and Super Admin legitimate access is preserved', async () => {
  await assert.doesNotReject(getDoc(doc(as('coord-cse'), 'attendance', 'a1')));
  await assert.rejects(getDoc(doc(as('coord-cse'), 'attendance', 'a2')));
  await assert.doesNotReject(getDoc(doc(as('coord-eee'), 'attendance', 'a2')));
  await assert.doesNotReject(getDoc(doc(as('admin'), 'attendance', 'a1')));
  await assert.doesNotReject(getDoc(doc(as('admin'), 'attendance', 'a2')));
});

test('CR attendance permissions are unchanged (own records only)', async () => {
  await assert.doesNotReject(getDoc(doc(as('cr-cse'), 'attendance', 'a1')));
  await assert.rejects(getDoc(doc(as('cr-cse'), 'attendance', 'a2')));
  await assert.rejects(
    getDocs(query(collection(as('cr-cse'), 'attendance'), where('department', '==', 'CSE'))),
  );
});

test('Attendance write ownership was not broadened', async () => {
  // Assigned teacher can create for the owned course.
  await assert.doesNotReject(
    setDoc(
      doc(as('teacher-cse'), 'attendance', 'a3'),
      attendance('c1', 'CSE', 'S2', 'teacher-cse'),
    ),
  );

  // A different teacher cannot create for that course.
  await assert.rejects(
    setDoc(
      doc(as('teacher-eee'), 'attendance', 'a4'),
      attendance('c1', 'CSE', 'S2', 'teacher-eee'),
    ),
  );

  // Existing Coordinator and Super Admin write behavior is unchanged.
  await assert.doesNotReject(
    setDoc(
      doc(as('coord-cse'), 'attendance', 'a5'),
      attendance('c1', 'CSE', 'S2', 'coord-cse'),
    ),
  );
  await assert.doesNotReject(
    setDoc(
      doc(as('admin'), 'attendance', 'a6'),
      attendance('c2', 'EEE', 'S2', 'admin'),
    ),
  );

  // A course ID that does not match the rest of the payload is rejected.
  await assert.rejects(
    setDoc(
      doc(as('teacher-cse'), 'attendance', 'a7'),
      attendance('c1', 'EEE', 'S2', 'teacher-cse'),
    ),
  );

  // A nonexistent course ID is rejected.
  await assert.rejects(
    setDoc(
      doc(as('teacher-cse'), 'attendance', 'a8'),
      attendance('missing-course', 'CSE', 'S2', 'teacher-cse'),
    ),
  );
});
