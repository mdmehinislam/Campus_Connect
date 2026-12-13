import test from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import worker, {
  attendanceMarkForPercent,
  fixedWeightFor,
  COMPONENT_DEFINITIONS,
  COMPONENT_ORDER,
  COMPONENT_STATUS,
  MAX_FIRESTORE_COMMIT_WRITES,
  componentKeyForAssessment,
  attendanceSummary,
  aggregateAssignmentMarks,
  buildComponentPublishWrites,
  COMPONENT_SUBMIT_ROLES,
  ATTENDANCE_SYNC_ROLES,
  getAttendanceMetadataRepairPlan,
} from '../src/index.js';

test('health endpoint is public and returns the expected service identity', async () => {
  const response = await worker.fetch(
    new Request('https://grade.example/health'),
    { CORS_ORIGIN: '*' },
  );

  assert.equal(response.status, 200);
  assert.equal(response.headers.get('access-control-allow-origin'), '*');
  assert.deepEqual(await response.json(), {
    success: true,
    service: 'campus-connect-grade-api',
  });
});

test('preflight requests return 204 with CORS headers', async () => {
  const response = await worker.fetch(
    new Request('https://grade.example/api/teacher/courses', {
      method: 'OPTIONS',
    }),
    { CORS_ORIGIN: 'https://app.example' },
  );

  assert.equal(response.status, 204);
  assert.equal(response.headers.get('access-control-allow-origin'), 'https://app.example');
  assert.match(response.headers.get('access-control-allow-methods') ?? '', /POST/);
});


test('fixed assessment weights match the canonical 100-mark structure', () => {
  assert.equal(fixedWeightFor({ type: 'final', title: 'Final Exam' }), 40);
  assert.equal(fixedWeightFor({ type: 'midterm', title: 'Midterm' }), 30);
  assert.equal(fixedWeightFor({ type: 'attendance', title: 'Attendance' }), 5);
  assert.equal(fixedWeightFor({ type: 'assignment', title: 'Combined Assignments' }), 10);
  assert.equal(fixedWeightFor({ type: 'quiz', title: 'CT' }), 10);
  assert.equal(fixedWeightFor({ type: 'presentation', title: 'Presentation' }), 5);
  assert.equal(fixedWeightFor({ type: 'custom', title: 'Custom' }), null);
});


test('attendance marks follow the 5-mark attendance policy', () => {
  assert.deepEqual(attendanceMarkForPercent(100, 10), { score: 5, markStatus: 'present' });
  assert.deepEqual(attendanceMarkForPercent(80, 10), { score: 5, markStatus: 'present' });
  assert.deepEqual(attendanceMarkForPercent(79.99, 10), { score: 4, markStatus: 'present' });
  assert.deepEqual(attendanceMarkForPercent(70, 10), { score: 4, markStatus: 'present' });
  assert.deepEqual(attendanceMarkForPercent(69.99, 10), { score: 3, markStatus: 'present' });
  assert.deepEqual(attendanceMarkForPercent(0, 10), { score: 0, markStatus: 'present' });
});

test('attendance without recorded classes remains incomplete, not zero attendance', () => {
  assert.deepEqual(attendanceMarkForPercent(0, 0), { score: 0, markStatus: 'incomplete' });
});

test('canonical component maxima total exactly 100', () => {
  const total = COMPONENT_ORDER.reduce(
    (sum, key) => sum + COMPONENT_DEFINITIONS[key].maxMarks,
    0,
  );
  assert.equal(total, 100);
  assert.deepEqual(COMPONENT_ORDER, [
    'attendance',
    'ct',
    'midterm',
    'final',
    'assignment',
    'presentation',
  ]);
});

test('assessments map to the canonical component keys', () => {
  assert.equal(componentKeyForAssessment({ type: 'final', title: 'Final Exam' }), 'final');
  assert.equal(componentKeyForAssessment({ type: 'midterm', title: 'Midterm' }), 'midterm');
  assert.equal(componentKeyForAssessment({ type: 'quiz', title: 'CT' }), 'ct');
  assert.equal(componentKeyForAssessment({ type: 'quiz', title: 'Class Test 1' }), 'ct');
  assert.equal(componentKeyForAssessment({ type: 'assignment', title: 'Combined Assignments' }), 'assignment');
  assert.equal(componentKeyForAssessment({ type: 'presentation', title: 'Presentation' }), 'presentation');
  assert.equal(componentKeyForAssessment({ type: 'attendance', title: 'Attendance' }), 'attendance');
  assert.equal(componentKeyForAssessment({ type: 'custom', title: 'Custom' }), null);
});

test('attendance uses distinct held sessions, counts Late, and ignores cancelled classes', () => {
  const summary = attendanceSummary([
    { studentUid: 's1', date: '2026-01-01', attendanceStatus: 'Present' },
    { studentUid: 's2', date: '2026-01-01', attendanceStatus: 'Absent' },
    { studentUid: 's1', date: '2026-01-02', attendanceStatus: 'Late' },
    { studentUid: 's2', date: '2026-01-02', attendanceStatus: 'Present' },
    { studentUid: 's1', date: '2026-01-03', attendanceStatus: 'Cancelled' },
    { studentUid: 's2', date: '2026-01-03', attendanceStatus: 'Cancelled' },
  ]);

  // Cancelled 2026-01-03 must not count as a held session.
  assert.equal(summary.heldSessions.size, 2);
  assert.equal(summary.attendedByUid.get('s1').size, 2);
  // s2 has no record for 2026-01-02? It does; but test a student missing a held day:
  const missing = attendanceSummary([
    { studentUid: 's1', date: '2026-01-01', attendanceStatus: 'Present' },
    { studentUid: 's2', date: '2026-01-01', attendanceStatus: 'Present' },
    { studentUid: 's1', date: '2026-01-02', attendanceStatus: 'Present' },
  ]);
  assert.equal(missing.heldSessions.size, 2);
  assert.equal(missing.attendedByUid.get('s2').size, 1);
});

test('assignment aggregation uses the graded ratio and never silently zeroes missing work', () => {
  const assignments = [
    { id: 'a1', title: 'A1', maxMarks: 100, dueAt: '2026-01-01T00:00:00Z' },
    { id: 'a2', title: 'A2', maxMarks: 50, dueAt: '2026-01-01T00:00:00Z' },
  ];
  const now = Date.parse('2026-02-01T00:00:00Z');
  const submissionsByAssignment = new Map([
    ['a1', [{ assignmentId: 'a1', userId: 's1', status: 'graded', marks: 80 }]],
    ['a2', [{ assignmentId: 'a2', userId: 's1', status: 'graded', marks: 40 }]],
  ]);

  const complete = aggregateAssignmentMarks({
    assignments,
    submissionsByAssignment,
    studentUid: 's1',
    now,
  });
  assert.equal(complete.incomplete, false);
  assert.deepEqual(complete.incompleteReasons, []);
  assert.equal(complete.maximum, 150);
  assert.equal(complete.obtained, 120);
  assert.equal(complete.percentage, 80);

  const missingSubmission = aggregateAssignmentMarks({
    assignments,
    submissionsByAssignment: new Map([
      ['a1', [{ assignmentId: 'a1', userId: 's1', status: 'graded', marks: 80 }]],
    ]),
    studentUid: 's1',
    now,
  });
  assert.equal(missingSubmission.incomplete, true);
  assert.deepEqual(missingSubmission.incompleteReasons, ['A2: no submission/grade record']);
  assert.equal(missingSubmission.percentage, null);

  const ungraded = aggregateAssignmentMarks({
    assignments,
    submissionsByAssignment: new Map([
      ['a1', [{ assignmentId: 'a1', userId: 's1', status: 'submitted', marks: null }]],
      ['a2', [{ assignmentId: 'a2', userId: 's1', status: 'graded', marks: 40 }]],
    ]),
    studentUid: 's1',
    now,
  });
  assert.equal(ungraded.incomplete, true);
  assert.deepEqual(ungraded.incompleteReasons, ['A1: submitted but not graded']);
  assert.equal(ungraded.percentage, null);

  const future = aggregateAssignmentMarks({
    assignments: [
      { id: 'a3', title: 'A3', maxMarks: 20, dueAt: '2027-01-01T00:00:00Z' },
    ],
    submissionsByAssignment: new Map(),
    studentUid: 's1',
    now,
  });
  assert.equal(future.incomplete, true);
  assert.deepEqual(future.incompleteReasons, ['A3: not due yet']);
  assert.equal(future.percentage, null);
});


test('locked-component missing resolution is persisted as auditable record (effect applied only after revision re-sync)', () => {
  // The worker now stores the decision even when component is locked; the
  // aggregation must still compute the intended final outcome once re-synced.
  const assignments = [
    { id: 'a1', title: 'A1', maxMarks: 10, dueAt: '2026-01-01T00:00:00Z' },
  ];
  const result = aggregateAssignmentMarks({
    assignments,
    submissionsByAssignment: new Map(),
    missingResolutionsByAssignment: new Map([
      ['a1', [{ assignmentId: 'a1', studentUid: 's1', decision: 'not_submitted_zero', reason: 'Did not submit after deadline', resolvedBy: 'teacher-1', resolvedAt: '2026-02-01T00:00:00Z' }]],
    ]),
    studentUid: 's1',
    now: Date.parse('2026-02-01T00:00:00Z'),
  });
  assert.equal(result.incomplete, false);
  assert.equal(result.obtained, 0);
  assert.equal(result.maximum, 10);
  assert.equal(result.percentage, 0);
});
test('missing submission remains incomplete by default (no auto-zero)', () => {
  const assignments = [
    { id: 'a1', title: 'A1', maxMarks: 10, dueAt: '2026-01-01T00:00:00Z' },
  ];
  const result = aggregateAssignmentMarks({
    assignments,
    submissionsByAssignment: new Map(),
    missingResolutionsByAssignment: new Map(),
    studentUid: 's1',
    now: Date.parse('2026-02-01T00:00:00Z'),
  });
  assert.equal(result.incomplete, true);
  assert.deepEqual(result.incompleteReasons, ['A1: no submission/grade record']);
  assert.equal(result.percentage, null);
});

test('explicit teacher-confirmed missing resolution counts as 0 only when record is valid', () => {
  const assignments = [
    { id: 'a1', title: 'A1', maxMarks: 10, dueAt: '2026-01-01T00:00:00Z' },
  ];
  const result = aggregateAssignmentMarks({
    assignments,
    submissionsByAssignment: new Map(),
    missingResolutionsByAssignment: new Map([
      ['a1', [{ assignmentId: 'a1', studentUid: 's1', decision: 'not_submitted_zero', reason: 'Did not submit', resolvedBy: 't1' }]],
    ]),
    studentUid: 's1',
    now: Date.parse('2026-02-01T00:00:00Z'),
  });
  assert.equal(result.incomplete, false);
  assert.equal(result.obtained, 0);
  assert.equal(result.maximum, 10);
  assert.equal(result.percentage, 0);
});

test('invalid/missing-reason resolution does not auto-zero', () => {
  const assignments = [
    { id: 'a1', title: 'A1', maxMarks: 10, dueAt: '2026-01-01T00:00:00Z' },
  ];
  const result = aggregateAssignmentMarks({
    assignments,
    submissionsByAssignment: new Map(),
    missingResolutionsByAssignment: new Map([
      ['a1', [{ assignmentId: 'a1', studentUid: 's1', decision: 'not_submitted_zero', reason: '   ' }]],
    ]),
    studentUid: 's1',
    now: Date.parse('2026-02-01T00:00:00Z'),
  });
  assert.equal(result.incomplete, true);
  assert.equal(result.percentage, null);
});

test('resolution applies only to matching student and allows combined sync once all resolved/graded', () => {
  const assignments = [
    { id: 'a1', title: 'A1', maxMarks: 10, dueAt: '2026-01-01T00:00:00Z' },
    { id: 'a2', title: 'A2', maxMarks: 20, dueAt: '2026-01-01T00:00:00Z' },
  ];
  const common = {
    assignments,
    now: Date.parse('2026-02-01T00:00:00Z'),
    submissionsByAssignment: new Map([
      ['a2', [{ assignmentId: 'a2', userId: 's1', status: 'graded', marks: 10 }]],
    ]),
    missingResolutionsByAssignment: new Map([
      ['a1', [{ assignmentId: 'a1', studentUid: 's1', decision: 'not_submitted_zero', reason: 'No submission after deadline' }]],
    ]),
  };
  const resolvedStudent = aggregateAssignmentMarks({ ...common, studentUid: 's1' });
  assert.equal(resolvedStudent.incomplete, false);
  assert.equal(resolvedStudent.obtained, 10);
  assert.equal(resolvedStudent.maximum, 30);
  assert.equal(resolvedStudent.percentage, 33.33);

  const otherStudent = aggregateAssignmentMarks({ ...common, studentUid: 's2' });
  assert.equal(otherStudent.incomplete, true);
  assert.deepEqual(otherStudent.incompleteReasons, ['A1: no submission/grade record', 'A2: no submission/grade record']);
});

test('assignment aggregation recognizes saved marks keyed by studentUid field', () => {
  // Some submission documents carry studentUid (not userId). The worker must
  // recognize existing saved/graded marks for the same enrolled student.
  const assignments = [
    { id: 'a1', title: 'A1', maxMarks: 10, dueAt: '2026-01-01T00:00:00Z' },
    { id: 'a2', title: 'A2', maxMarks: 10, dueAt: '2026-01-01T00:00:00Z' },
  ];
  const now = Date.parse('2026-02-01T00:00:00Z');

  const result = aggregateAssignmentMarks({
    assignments,
    submissionsByAssignment: new Map([
      ['a1', [{ assignmentId: 'a1', studentUid: 'nela-uid', status: 'graded', marks: 8 }]],
      ['a2', [{ assignmentId: 'a2', studentUid: 'nela-uid', status: 'graded', marks: 6 }]],
    ]),
    studentUid: 'nela-uid',
    now,
  });

  assert.equal(result.incomplete, false);
  assert.equal(result.obtained, 14);
  assert.equal(result.maximum, 20);
  assert.equal(result.percentage, 70);
});

test('two 10-mark assignments aggregate to exact 10-mark component contribution', () => {
  // Universal policy: A1 max 10, A2 max 10, combined raw 20 -> contributes 10%.
  // Formula: (obtained / possible) * 10 (component max). Percentage is ratio*100.
  const assignments = [
    { id: 'a1', title: 'Assignment 1', maxMarks: 10, dueAt: '2026-01-01T00:00:00Z' },
    { id: 'a2', title: 'Assignment 2', maxMarks: 10, dueAt: '2026-01-01T00:00:00Z' },
  ];
  const result = aggregateAssignmentMarks({
    assignments,
    submissionsByAssignment: new Map([
      ['a1', [{ assignmentId: 'a1', userId: 's1', status: 'graded', marks: 8 }]],
      ['a2', [{ assignmentId: 'a2', userId: 's1', status: 'graded', marks: 6 }]],
    ]),
    studentUid: 's1',
    now: Date.parse('2026-02-01T00:00:00Z'),
  });

  assert.equal(result.incomplete, false);
  assert.equal(result.obtained, 14);
  assert.equal(result.maximum, 20);
  assert.equal(result.percentage, 70); // 14/20 * 100 = 70%
  // Component contribution is normalized from percentage to component max 10.
  const componentMark = Math.round((result.percentage / 100) * COMPONENT_DEFINITIONS.assignment.maxMarks * 100) / 100;
  assert.equal(componentMark, 7); // 7 out of 10
  assert.equal(COMPONENT_DEFINITIONS.assignment.maxMarks, 10);
  assert.equal(COMPONENT_DEFINITIONS.assignment.weightage, 10);
});

test('Assignment 1 + Assignment 2 full marks produce exactly 10 marks; partial uses (obtained / possible) * 10', () => {
  const assignments = [
    { id: 'a1', title: 'Assignment 1', maxMarks: 10, dueAt: '2026-01-01T00:00:00Z' },
    { id: 'a2', title: 'Assignment 2', maxMarks: 10, dueAt: '2026-01-01T00:00:00Z' },
  ];

  function resultFor(marksA1, marksA2) {
    return aggregateAssignmentMarks({
      assignments,
      submissionsByAssignment: new Map([
        ['a1', [{ assignmentId: 'a1', userId: 's1', status: 'graded', marks: marksA1 }]],
        ['a2', [{ assignmentId: 'a2', userId: 's1', status: 'graded', marks: marksA2 }]],
      ]),
      studentUid: 's1',
      now: Date.parse('2026-02-01T00:00:00Z'),
    });
  }

  const full = resultFor(10, 10);
  assert.equal(full.obtained, 20);
  assert.equal(full.maximum, 20);
  assert.equal((full.obtained / full.maximum) * 10, 10);

  const partial = resultFor(8, 6);
  assert.equal(partial.obtained, 14);
  assert.equal(partial.maximum, 20);
  assert.equal((partial.obtained / partial.maximum) * 10, 7);
});

test('component publication builds a single atomic commit for small batches', () => {
  const result = buildComponentPublishWrites({
    course: { id: 'CSE341', code: 'CSE341', title: 'Compiler Design', department: 'BSc in CSE', semester: '4th Semester' },
    componentKey: 'ct',
    definition: { title: 'CT', maxMarks: 10, weightage: 10 },
    students: [
      { studentUid: 's1', marks: 8, markStatus: 'present' },
      { studentUid: 's2', marks: 4, markStatus: 'present' },
    ],
    version: 3,
    actor: { uid: 'coordinator-1' },
  });

  assert.equal(result.atomicallyIncludeStatus, true);
  assert.equal(result.writes.length, 3);
  assert.equal(result.writes[0].collection, 'publishedComponentMarks');
  assert.equal(result.writes[0].id, 'CSE341_ct_s1');
  assert.equal(result.writes[0].data.status, 'published');
  assert.equal(result.writes[1].collection, 'publishedComponentMarks');
  assert.equal(result.writes[1].id, 'CSE341_ct_s2');
  assert.equal(result.writes[2].collection, 'gradeComponents');
  assert.equal(result.writes[2].id, 'CSE341_ct');
  assert.equal(result.writes[2].data.status, 'published');
});

test('component publication stays within the Firestore transaction write limit', () => {
  const oneStudent = buildComponentPublishWrites({
    course: { id: 'CSE341', code: 'CSE341', title: 'Compiler Design', department: 'BSc in CSE', semester: '4th Semester' },
    componentKey: 'final',
    definition: { title: 'Final', maxMarks: 40, weightage: 40 },
    students: [{ studentUid: 's1', marks: 32, markStatus: 'present' }],
    version: 1,
    actor: { uid: 'admin-1' },
  });

  assert.equal(oneStudent.atomicallyIncludeStatus, true);
  assert.equal(oneStudent.writes.length, 2);

  const atLimit = buildComponentPublishWrites({
    course: { id: 'CSE341', code: 'CSE341', title: 'Compiler Design', department: 'BSc in CSE', semester: '4th Semester' },
    componentKey: 'presentation',
    definition: { title: 'Presentation', maxMarks: 5, weightage: 5 },
    students: Array.from({ length: 500 }, (_, index) => ({
      studentUid: `s-${index}`,
      marks: 2,
      markStatus: 'present',
    })),
    version: 1,
    actor: { uid: 'admin-1' },
  });

  // 500 mark writes reach the transaction limit; the separate component status
  // write cannot fit in the same transaction, so the status is updated after.
  assert.equal(atLimit.atomicallyIncludeStatus, false);
  assert.equal(atLimit.writes.length, 500);
  assert.equal(atLimit.writes[0].collection, 'publishedComponentMarks');
  assert.equal(atLimit.writes[499].collection, 'publishedComponentMarks');

  const oversized = buildComponentPublishWrites({
    course: { id: 'CSE341', code: 'CSE341', title: 'Compiler Design', department: 'BSc in CSE', semester: '4th Semester' },
    componentKey: 'midterm',
    definition: { title: 'Midterm', maxMarks: 30, weightage: 30 },
    students: Array.from({ length: 501 }, (_, index) => ({
      studentUid: `s-${index}`,
      marks: 10,
      markStatus: 'present',
    })),
    version: 1,
    actor: { uid: 'admin-1' },
  });

  assert.equal(oversized.atomicallyIncludeStatus, false);
  assert.equal(oversized.writes.length, 501);
  assert.ok(oversized.writes.length > MAX_FIRESTORE_COMMIT_WRITES);
});

test('component submit allowlist contains only Teacher', () => {
  // Component submission is teacher-owned; coordinators/admins must not submit.
  assert.ok(Array.isArray(COMPONENT_SUBMIT_ROLES));
  assert.equal(COMPONENT_SUBMIT_ROLES.length, 1);
  assert.deepEqual([...COMPONENT_SUBMIT_ROLES], ['Teacher']);

  assert.equal(COMPONENT_SUBMIT_ROLES.includes('Teacher'), true);
  assert.equal(COMPONENT_SUBMIT_ROLES.includes('Program Coordinator'), false);
  assert.equal(COMPONENT_SUBMIT_ROLES.includes('Department Admin'), false);
  assert.equal(COMPONENT_SUBMIT_ROLES.includes('Super Admin'), false);
});

test('attendance sync allowlist matches attendance-management roles', () => {
  // Attendance save is available to Teacher/Coordinator/Super Admin; sync must not block them.
  assert.ok(Array.isArray(ATTENDANCE_SYNC_ROLES));
  assert.deepEqual([...ATTENDANCE_SYNC_ROLES], [
    'Teacher',
    'Program Coordinator',
    'Department Admin',
    'Super Admin',
  ]);

  assert.equal(ATTENDANCE_SYNC_ROLES.includes('Teacher'), true);
  assert.equal(ATTENDANCE_SYNC_ROLES.includes('Program Coordinator'), true);
  assert.equal(ATTENDANCE_SYNC_ROLES.includes('Department Admin'), true);
  assert.equal(ATTENDANCE_SYNC_ROLES.includes('Super Admin'), true);
  assert.equal(ATTENDANCE_SYNC_ROLES.includes('Student'), false);
});




function makeRepairEnv() {
  const { privateKey } = generateKeyPairSync('rsa', {
    modulusLength: 2048,
    privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
  });
  return {
    FIREBASE_PROJECT_ID: 'test-project',
    FIREBASE_API_KEY: 'test-api-key',
    CORS_ORIGIN: '*',
    FIREBASE_SERVICE_ACCOUNT_JSON: JSON.stringify({
      client_email: 'svc@test-project.iam.gserviceaccount.com',
      private_key: privateKey,
    }),
  };
}

function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json' },
  });
}

function toFirestoreFields(obj) {
  const fields = {};
  for (const [k, v] of Object.entries(obj || {})) {
    if (k === '__updateTime' || k === '__id') continue;
    if (v === null || v === undefined) fields[k] = { nullValue: null };
    else if (typeof v === 'string') fields[k] = { stringValue: v };
    else if (typeof v === 'boolean') fields[k] = { booleanValue: v };
    else if (typeof v === 'number') fields[k] = Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
    else if (typeof v === 'object' && v.__serverTimestamp) fields[k] = { timestampValue: new Date().toISOString() };
    else if (Array.isArray(v)) fields[k] = { arrayValue: { values: v.map((x) => typeof x === 'string' ? { stringValue: x } : { stringValue: String(x) }) } };
    else if (typeof v === 'object') fields[k] = { mapValue: { fields: toFirestoreFields(v) } };
    else fields[k] = { stringValue: String(v) };
  }
  return fields;
}

function makeRepairFetchMock({ profile, course, attendanceAssessments, assessmentGetMeta, patchResponses }) {
  const calls = [];
  const state = {
    assessmentGetMeta: assessmentGetMeta ? { ...assessmentGetMeta } : (attendanceAssessments[0] ? { ...attendanceAssessments[0] } : null),
    patchResponses: patchResponses || {},
  };

  const fetchMock = async (url, options = {}) => {
    const u = String(url);
    const method = (options.method || 'GET').toUpperCase();
    let body = null;
    if (options.body) {
      try { body = JSON.parse(options.body); } catch { body = String(options.body); }
    }
    calls.push({ url: u, method, body, headers: options.headers || {} });

    if (u.includes('identitytoolkit.googleapis.com/v1/accounts:lookup')) {
      return jsonResponse({ users: [{ localId: profile.uid, email: profile.email || 'u@example.com', disabled: false }] });
    }
    if (u.includes('oauth2.googleapis.com/token')) {
      return jsonResponse({ access_token: 'test-access-token', expires_in: 3600 });
    }
    if (u.includes(':runQuery')) {
      const structured = body.structuredQuery;
      const collection = structured?.from?.[0]?.collectionId;
      if (collection === 'assessments') {
        const filters = [];
        const where = structured.where;
        if (where?.fieldFilter) filters.push(where.fieldFilter);
        if (where?.compositeFilter?.filters) filters.push(...where.compositeFilter.filters.map((f) => f.fieldFilter));
        let rows = [...attendanceAssessments];
        for (const f of filters) {
          if (f?.field?.fieldPath === 'courseId') rows = rows.filter((r) => r.courseId === f.value.stringValue);
        }
        return jsonResponse(rows.map((doc) => ({
          document: {
            name: `projects/test-project/databases/(default)/documents/assessments/${doc.id}`,
            fields: toFirestoreFields(doc),
            updateTime: doc.__updateTime || '2026-01-01T00:00:00Z',
          },
        })));
      }
      return jsonResponse([]);
    }

    const docMatch = u.match(/\/documents\/([^?]+?)(?:\?|$)/);
    if (docMatch) {
      const path = decodeURIComponent(docMatch[1]);
      const [collection, ...rest] = path.split('/');
      const id = rest.join('/');
      if (method === 'GET') {
        if (collection === 'users' && id === profile.uid) {
          return jsonResponse({ name: `.../users/${id}`, fields: toFirestoreFields(profile) });
        }
        if (collection === 'courses' && id === course.id) {
          return jsonResponse({ name: `.../courses/${id}`, fields: toFirestoreFields(course) });
        }
        if (collection === 'assessments' && id === (state.assessmentGetMeta?.id || attendanceAssessments[0]?.id)) {
          const doc = state.assessmentGetMeta;
          if (!doc) return jsonResponse({ error: { message: 'Not found' } }, 404);
          return jsonResponse({ name: `.../assessments/${id}`, fields: toFirestoreFields(doc), updateTime: doc.__updateTime || '2026-01-01T00:00:00Z' });
        }
        return jsonResponse({ error: { message: 'Not found' } }, 404);
      }
      if (method === 'PATCH') {
        const key = `${collection}/${id}`;
        if (state.patchResponses[key]) {
          const r = state.patchResponses[key];
          return jsonResponse(r.body || { error: { message: r.message || 'failed' } }, r.status || 409);
        }
        return jsonResponse({ name: `.../${key}`, fields: body?.fields || {}, updateTime: '2026-01-02T00:00:00Z' });
      }
    }

    if (u.includes(':commit')) return jsonResponse({ writeResults: [] });
    return jsonResponse({ error: { message: `Unhandled mock: ${method} ${u}` } }, 500);
  };

  return { fetchMock, calls, state };
}

async function callRepair({ profile, course, attendanceAssessments, assessmentGetMeta, body, patchResponses }) {
  const env = makeRepairEnv();
  const { fetchMock, calls, state } = makeRepairFetchMock({ profile, course, attendanceAssessments, assessmentGetMeta, patchResponses });
  const originalFetch = globalThis.fetch;
  const originalRandomUUID = crypto.randomUUID;
  globalThis.fetch = fetchMock;
  crypto.randomUUID = () => 'audit-uuid-1';
  try {
    const response = await worker.fetch(new Request('https://grade.example/api/assessments/attendance/repair-metadata', {
      method: 'POST',
      headers: { 'Authorization': 'Bearer id-token', 'content-type': 'application/json' },
      body: JSON.stringify(body),
    }), env);
    const data = await response.json();
    return { response, data, calls, state };
  } finally {
    globalThis.fetch = originalFetch;
    crypto.randomUUID = originalRandomUUID;
  }
}
test('attendance metadata repair plan detects mismatches across departments/semesters and preserves identity fields', () => {
  const baseAssessment = {
    id: 'attendance_course_1',
    courseId: 'course-1',
    type: 'attendance',
    status: 'active',
    maxMarks: 5,
    weightage: 5,
    department: 'EEE',
    semester: '2nd Semester',
    courseCode: 'OLD',
    courseTitle: 'Old Title',
    teacherUid: 'old-teacher',
  };

  const plan = getAttendanceMetadataRepairPlan({
    course: { id: 'course-1', department: 'BSc in EEE', semester: '3rd Semester', code: 'EEE 201', title: 'Circuits', teacherUid: 'new-teacher' },
    assessment: baseAssessment,
  });
  assert.equal(plan.ok, true);
  assert.equal(plan.needsRepair, true);
  assert.deepEqual(plan.changedFields.sort(), ['courseCode', 'courseTitle', 'department', 'semester', 'teacherUid'].sort());
  assert.equal(plan.patch.department, 'BSc in EEE');
  assert.equal(plan.patch.semester, '3rd Semester');
  assert.equal(plan.patch.teacherUid, 'new-teacher');
  assert.equal(baseAssessment.id, 'attendance_course_1');
  assert.equal(baseAssessment.courseId, 'course-1');
  assert.equal(baseAssessment.maxMarks, 5);
  assert.equal(baseAssessment.weightage, 5);
});

test('attendance metadata repair plan treats CSE/BSc in CSE as compatible (no false mismatch)', () => {
  const plan = getAttendanceMetadataRepairPlan({
    course: { id: 'c1', department: 'CSE', semester: '6th Semester', code: 'CSE 341', title: 'Advanced Programming', teacherUid: 't1' },
    assessment: { id: 'a1', courseId: 'c1', type: 'attendance', status: 'active', maxMarks: 5, weightage: 5, department: 'BSc in CSE', semester: '6th Semester', courseCode: 'CSE 341', courseTitle: 'Advanced Programming', teacherUid: 't1' },
  });
  assert.equal(plan.ok, true);
  assert.equal(plan.needsRepair, false);
  assert.deepEqual(plan.changedFields, []);
});

test('attendance metadata repair plan refuses invalid/ambiguous-unsafe config', () => {
  const badStatus = getAttendanceMetadataRepairPlan({
    course: { id: 'c1', department: 'CSE', semester: '1st Semester', code: 'CSE 101', title: 'Intro' },
    assessment: { id: 'a1', courseId: 'c1', type: 'attendance', status: 'inactive', maxMarks: 5, weightage: 5, department: 'CSE', semester: '1st Semester' },
  });
  assert.equal(badStatus.ok, false);
  assert.match(badStatus.issues.join(','), /status=inactive/);

  const badMarks = getAttendanceMetadataRepairPlan({
    course: { id: 'c1', department: 'BBA', semester: '4th Semester', code: 'BBA 201', title: 'Marketing' },
    assessment: { id: 'a1', courseId: 'c1', type: 'attendance', status: 'active', maxMarks: 10, weightage: 10, department: 'BBA', semester: '4th Semester' },
  });
  assert.equal(badMarks.ok, false);
  assert.match(badMarks.issues.join(','), /maxMarks=10/);
  assert.match(badMarks.issues.join(','), /weightage=10/);
});


test('repair metadata preview is read-only (confirm:false makes no Firestore writes)', async () => {
  const profile = { uid: 'coord-1', role: 'Program Coordinator', department: 'BSc in EEE' };
  const course = { id: 'course-1', code: 'EEE 201', title: 'Circuits', department: 'BSc in EEE', semester: '3rd Semester', teacherUid: 't1' };
  const assessment = { id: 'assess-1', courseId: 'course-1', type: 'attendance', status: 'active', maxMarks: 5, weightage: 5, department: 'EEE', semester: '2nd Semester', courseCode: 'OLD', courseTitle: 'Old', teacherUid: 't1' };
  const { response, data, calls } = await callRepair({
    profile,
    course,
    attendanceAssessments: [assessment],
    body: { courseId: 'course-1', confirm: false },
  });

  assert.equal(response.status, 200);
  assert.equal(data.success, true);
  assert.equal(data.repaired, false);
  assert.equal(data.needsRepair, true);
  assert.deepEqual(data.changedFields.slice().sort(), ['courseCode', 'courseTitle', 'department', 'semester'].slice().sort());
  const writes = calls.filter((c) => c.method === 'PATCH' || (c.method === 'POST' && c.url.includes(':commit')));
  assert.deepEqual(writes, []);
});

test('repair metadata enforces coordinator/department admin department restriction; Super Admin can cross-department', async () => {
  const course = { id: 'course-1', code: 'CSE 101', title: 'Intro', department: 'BSc in CSE', semester: '1st Semester', teacherUid: 't1' };
  const assessment = { id: 'assess-1', courseId: 'course-1', type: 'attendance', status: 'active', maxMarks: 5, weightage: 5, department: 'CSE', semester: '2nd Semester', courseCode: 'CSE 101', courseTitle: 'Intro', teacherUid: 't1' };

  const deniedCoordinator = await callRepair({
    profile: { uid: 'coord-1', role: 'Program Coordinator', department: 'BBA' },
    course,
    attendanceAssessments: [assessment],
    body: { courseId: 'course-1', confirm: false },
  });
  assert.equal(deniedCoordinator.response.status, 403);
  assert.match(String(deniedCoordinator.data.error), /not assigned|own department/i);
  assert.equal(deniedCoordinator.calls.some((c) => c.method === 'PATCH' || (c.method === 'POST' && c.url.includes(':commit'))), false);

  const deniedLegacyAdmin = await callRepair({
    profile: { uid: 'admin-1', role: 'Department Admin', department: 'BBA' },
    course,
    attendanceAssessments: [assessment],
    body: { courseId: 'course-1', confirm: true },
  });
  assert.equal(deniedLegacyAdmin.response.status, 403);
  assert.equal(deniedLegacyAdmin.calls.some((c) => c.method === 'PATCH' || (c.method === 'POST' && c.url.includes(':commit'))), false);

  const superAdmin = await callRepair({
    profile: { uid: 'super-1', role: 'Super Admin', department: 'BBA' },
    course,
    attendanceAssessments: [assessment],
    body: { courseId: 'course-1', confirm: false },
  });
  assert.equal(superAdmin.response.status, 200);
  assert.equal(superAdmin.data.needsRepair, true);
  assert.equal(superAdmin.calls.some((c) => c.method === 'PATCH' || (c.method === 'POST' && c.url.includes(':commit'))), false);
});

test('repair metadata returns 409 for duplicate attendance assessments and makes no writes', async () => {
  const profile = { uid: 'super-1', role: 'Super Admin', department: 'Any' };
  const course = { id: 'course-1', code: 'LLB 101', title: 'Law', department: 'LLB', semester: '1st Semester', teacherUid: 't1' };
  const a1 = { id: 'a1', courseId: 'course-1', type: 'attendance', status: 'active', maxMarks: 5, weightage: 5, department: 'LLB', semester: '1st Semester' };
  const a2 = { id: 'a2', courseId: 'course-1', type: 'attendance', status: 'active', maxMarks: 5, weightage: 5, department: 'LLB', semester: '1st Semester' };
  const { response, data, calls } = await callRepair({
    profile,
    course,
    attendanceAssessments: [a1, a2],
    body: { courseId: 'course-1', confirm: true },
  });

  assert.equal(response.status, 409);
  assert.match(String(data.error), /Multiple Attendance assessments exist/);
  assert.equal(calls.some((c) => c.method === 'PATCH' || (c.method === 'POST' && c.url.includes(':commit'))), false);
});

test('confirmed repair updates existing assessment in place and preserves identity/marks; writes audit', async () => {
  const profile = { uid: 'coord-1', role: 'Program Coordinator', department: 'BSc in CSE' };
  const course = { id: 'CSE341', code: 'CSE 341', title: 'Advanced Programming', department: 'CSE', semester: '6th Semester', teacherUid: 'teacher-1' };
  const assessment = {
    id: 'attendance_CSE341',
    courseId: 'CSE341',
    type: 'attendance',
    status: 'active',
    maxMarks: 5,
    weightage: 5,
    department: 'WrongDept',
    semester: '5th Semester',
    courseCode: 'OLD341',
    courseTitle: 'Old title',
    teacherUid: 'teacher-1',
    assessmentKey: 'attendance_v1',
    title: 'Attendance',
    someUnrelatedField: 'keep-me',
    __updateTime: '2026-01-01T00:00:00Z',
  };

  const { response, data, calls } = await callRepair({
    profile,
    course,
    attendanceAssessments: [assessment],
    assessmentGetMeta: { ...assessment },
    body: { courseId: 'CSE341', confirm: true },
  });

  assert.equal(response.status, 200);
  assert.equal(data.repaired, true);
  assert.equal(data.assessmentId, 'attendance_CSE341');

  const assessmentPatch = calls.find((c) => c.method === 'PATCH' && c.url.includes('/documents/assessments/attendance_CSE341'));
  assert.ok(assessmentPatch, 'expected assessment patch');
  // uses precondition updateTime
  assert.match(assessmentPatch.url, /currentDocument\.updateTime=2026-01-01T00%3A00%3A00Z/);
  const patchFields = assessmentPatch.body.fields;
  // changed metadata
  assert.equal(patchFields.department.stringValue, 'CSE');
  assert.equal(patchFields.semester.stringValue, '6th Semester');
  assert.equal(patchFields.courseCode.stringValue, 'CSE 341');
  assert.equal(patchFields.courseTitle.stringValue, 'Advanced Programming');
  // identity/marks/config must not be patched
  for (const forbidden of ['id', 'courseId', 'type', 'status', 'maxMarks', 'weightage', 'assessmentKey', 'marks', 'someUnrelatedField']) {
    assert.equal(Object.prototype.hasOwnProperty.call(patchFields, forbidden), false, 'must not patch ' + forbidden);
  }
  assert.ok(patchFields.metadataRepairedAt);
  assert.equal(patchFields.metadataRepairedBy.stringValue, 'coord-1');

  const auditPatch = calls.find((c) => c.method === 'PATCH' && c.url.includes('/documents/auditLogs/audit-uuid-1'));
  assert.ok(auditPatch, 'expected audit log write');
  const audit = auditPatch.body.fields;
  assert.equal(audit.action.stringValue, 'REPAIR_ATTENDANCE_ASSESSMENT_METADATA');
  assert.equal(audit.actorUid.stringValue, 'coord-1');
  assert.equal(audit.actorRole.stringValue, 'Program Coordinator');
  assert.equal(audit.courseId.stringValue, 'CSE341');
  assert.equal(audit.assessmentId.stringValue, 'attendance_CSE341');
  const changed = (audit.changedFields.arrayValue.values || []).map((v) => v.stringValue).sort();
  assert.deepEqual(changed, ['courseCode', 'courseTitle', 'department', 'semester'].slice().sort());
  assert.equal(audit.before.mapValue.fields.department.stringValue, 'WrongDept');
  assert.equal(audit.after.mapValue.fields.department.stringValue, 'CSE');

  // No other document patches (no marks/assessmentMarks/submissions/publication state)
  const allPatches = calls.filter((c) => c.method === 'PATCH');
  assert.deepEqual(allPatches.map((c) => c.url).filter((u) => !u.includes('/documents/assessments/attendance_CSE341') && !u.includes('/documents/auditLogs/audit-uuid-1')), []);
});

test('stale/concurrent repair fails when precondition updateTime no longer matches (no audit written)', async () => {
  const profile = { uid: 'super-1', role: 'Super Admin', department: 'X' };
  const course = { id: 'course-1', code: 'CSE 101', title: 'Intro', department: 'BSc in CSE', semester: '1st Semester', teacherUid: 't1' };
  const assessment = { id: 'assess-1', courseId: 'course-1', type: 'attendance', status: 'active', maxMarks: 5, weightage: 5, department: 'Wrong', semester: '1st Semester', courseCode: 'CSE 101', courseTitle: 'Intro', teacherUid: 't1', __updateTime: '2026-01-01T00:00:00Z' };

  const { response, data, calls } = await callRepair({
    profile,
    course,
    attendanceAssessments: [assessment],
    assessmentGetMeta: { ...assessment, __updateTime: '2026-01-01T00:00:00Z' },
    body: { courseId: 'course-1', confirm: true },
    patchResponses: {
      'assessments/assess-1': { status: 409, body: { error: { message: 'Document update precondition failed' } } },
    },
  });

  assert.equal(response.status, 409);
  assert.match(String(data.error), /precondition|failed|Could not|Firestore/i);
  // audit must not be written when assessment patch fails
  assert.equal(calls.some((c) => c.method === 'PATCH' && c.url.includes('/documents/auditLogs/')), false);
  // but the assessment patch was attempted with the precondition
  const assessmentPatch = calls.find((c) => c.method === 'PATCH' && c.url.includes('/documents/assessments/assess-1'));
  assert.ok(assessmentPatch);
  assert.match(assessmentPatch.url, /currentDocument\.updateTime=2026-01-01T00%3A00%3A00Z/);
});

test('preview/denied/duplicate do not create repair audit events', async () => {
  const course = { id: 'course-1', code: 'BBA 101', title: 'Biz', department: 'BBA', semester: '1st Semester', teacherUid: 't1' };
  const assessment = { id: 'assess-1', courseId: 'course-1', type: 'attendance', status: 'active', maxMarks: 5, weightage: 5, department: 'OLD', semester: '1st Semester', courseCode: 'BBA 101', courseTitle: 'Biz', teacherUid: 't1' };

  const preview = await callRepair({ profile: { uid: 'super-1', role: 'Super Admin', department: 'X' }, course, attendanceAssessments: [assessment], body: { courseId: 'course-1', confirm: false } });
  assert.equal(preview.data.needsRepair, true);
  assert.equal(preview.calls.some((c) => c.url.includes('/documents/auditLogs/')), false);

  const denied = await callRepair({ profile: { uid: 'coord-1', role: 'Program Coordinator', department: 'BSc in CSE' }, course, attendanceAssessments: [assessment], body: { courseId: 'course-1', confirm: false } });
  assert.equal(denied.response.status, 403);
  assert.equal(denied.calls.some((c) => c.url.includes('/documents/auditLogs/')), false);

  const duplicate = await callRepair({ profile: { uid: 'super-1', role: 'Super Admin', department: 'X' }, course, attendanceAssessments: [assessment, { ...assessment, id: 'assess-2' }], body: { courseId: 'course-1', confirm: true } });
  assert.equal(duplicate.response.status, 409);
  assert.equal(duplicate.calls.some((c) => c.url.includes('/documents/auditLogs/')), false);
});


async function callResolveMissing({ profile, course, assignment, enrollment, student, existingSubmissions = [], existingResolution = null, lockedComponent = null, body, now = Date.parse('2026-02-01T00:00:00Z') }) {
  const env = makeRepairEnv();
  const calls = [];
  const fetchMock = async (url, options = {}) => {
    const u = String(url);
    const method = (options.method || 'GET').toUpperCase();
    let reqBody = null;
    if (options.body) { try { reqBody = JSON.parse(options.body); } catch { reqBody = String(options.body); } }
    calls.push({ url: u, method, body: reqBody });
    if (u.includes('identitytoolkit.googleapis.com/v1/accounts:lookup')) return jsonResponse({ users: [{ localId: profile.uid, email: 't@example.com', disabled: false }] });
    if (u.includes('oauth2.googleapis.com/token')) return jsonResponse({ access_token: 'tok', expires_in: 3600 });
    if (u.includes(':runQuery')) {
      const collection = reqBody?.structuredQuery?.from?.[0]?.collectionId;
      if (collection === 'submissions') {
        return jsonResponse(existingSubmissions.map((doc) => ({ document: { name: '.../submissions/' + doc.id, fields: toFirestoreFields(doc) } })));
      }
      return jsonResponse([]);
    }
    const docMatch = u.match(/\/documents\/([^?]+?)(?:\?|$)/);
    if (docMatch) {
      const path = decodeURIComponent(docMatch[1]);
      const [collection, ...rest] = path.split('/');
      const id = rest.join('/');
      if (method === 'GET') {
        if (collection === 'users' && id === profile.uid) return jsonResponse({ name: '.../users/' + id, fields: toFirestoreFields(profile) });
        if (collection === 'users' && id === student.uid) return jsonResponse({ name: '.../users/' + id, fields: toFirestoreFields(student) });
        if (collection === 'courses' && id === course.id) return jsonResponse({ name: '.../courses/' + id, fields: toFirestoreFields(course) });
        if (collection === 'assignments' && id === assignment.id) return jsonResponse({ name: '.../assignments/' + id, fields: toFirestoreFields(assignment) });
        if (collection === 'courseEnrollments' && id === enrollment.id) return jsonResponse({ name: '.../enrollments/' + id, fields: toFirestoreFields(enrollment) });
        if (collection === 'gradeComponents' && id === lockedComponent?.id) return jsonResponse({ name: '.../gradeComponents/' + id, fields: toFirestoreFields(lockedComponent) });
        if (collection === 'assignmentMissingResolutions' && id === existingResolution?.id) return jsonResponse({ name: '.../assignmentMissingResolutions/' + id, fields: toFirestoreFields(existingResolution) });
        return jsonResponse({ error: { message: 'Not found' } }, 404);
      }
      if (method === 'PATCH') return jsonResponse({ name: '.../' + path, fields: reqBody?.fields || {} });
    }
    if (u.includes(':commit')) return jsonResponse({ writeResults: [] });
    return jsonResponse({ error: { message: 'Unhandled ' + method + ' ' + u } }, 500);
  };
  const originalFetch = globalThis.fetch;
  const originalNow = Date.now;
  const originalRandomUUID = crypto.randomUUID;
  globalThis.fetch = fetchMock;
  Date.now = () => now;
  crypto.randomUUID = () => 'audit-uuid-1';
  try {
    const response = await worker.fetch(new Request('https://grade.example/api/assignments/resolve-missing', {
      method: 'POST',
      headers: { Authorization: 'Bearer id-token', 'content-type': 'application/json' },
      body: JSON.stringify(body),
    }), env);
    const data = await response.json();
    return { response, data, calls };
  } finally {
    globalThis.fetch = originalFetch;
    Date.now = originalNow;
    crypto.randomUUID = originalRandomUUID;
  }
}

test('missing-submission resolve endpoint requires teacher role (coordinator denied)', async () => {
  const { response, data, calls } = await callResolveMissing({
    profile: { uid: 'coord-1', role: 'Program Coordinator', department: 'BSc in CSE' },
    course: { id: 'c1', code: 'CSE101', title: 'Intro', department: 'BSc in CSE', semester: '1st Semester', teacherUid: 't1' },
    assignment: { id: 'a1', courseId: 'c1', dueAt: '2026-01-01T00:00:00Z', department: 'BSc in CSE' },
    enrollment: { id: 'c1_s1', courseId: 'c1', studentUid: 's1', status: 'approved', department: 'BSc in CSE', semester: '1st Semester' },
    student: { uid: 's1', role: 'Student', department: 'BSc in CSE', semester: '1st Semester', name: 'S One', studentId: '001' },
    body: { assignmentId: 'a1', studentUid: 's1', reason: 'No submission', confirm: true, decision: 'not_submitted_zero' },
  });
  assert.equal(response.status, 403);
  assert.match(String(data.error), /not allowed|Access denied/i);
  assert.equal(calls.some((c) => c.method === 'PATCH' && c.url.includes('assignmentMissingResolutions')), false);
});

test('missing-submission resolve endpoint requires explicit confirmation', async () => {
  const { response, data } = await callResolveMissing({
    profile: { uid: 't1', role: 'Teacher', department: 'BSc in CSE' },
    course: { id: 'c1', code: 'CSE101', title: 'Intro', department: 'BSc in CSE', semester: '1st Semester', teacherUid: 't1' },
    assignment: { id: 'a1', courseId: 'c1', dueAt: '2026-01-01T00:00:00Z', department: 'BSc in CSE' },
    enrollment: { id: 'c1_s1', courseId: 'c1', studentUid: 's1', status: 'approved', department: 'BSc in CSE', semester: '1st Semester' },
    student: { uid: 's1', role: 'Student', department: 'BSc in CSE', semester: '1st Semester', name: 'S One', studentId: '001' },
    body: { assignmentId: 'a1', studentUid: 's1', reason: 'No submission', confirm: false, decision: 'not_submitted_zero' },
  });
  assert.equal(response.status, 400);
  assert.match(String(data.error), /Explicit confirmation is required/);
});

test('missing-submission resolve endpoint rejects before deadline and missing reason', async () => {
  const base = {
    profile: { uid: 't1', role: 'Teacher', department: 'BSc in CSE' },
    course: { id: 'c1', code: 'CSE101', title: 'Intro', department: 'BSc in CSE', semester: '1st Semester', teacherUid: 't1' },
    assignment: { id: 'a1', courseId: 'c1', dueAt: '2026-03-01T00:00:00Z', department: 'BSc in CSE' },
    enrollment: { id: 'c1_s1', courseId: 'c1', studentUid: 's1', status: 'approved', department: 'BSc in CSE', semester: '1st Semester' },
    student: { uid: 's1', role: 'Student', department: 'BSc in CSE', semester: '1st Semester', name: 'S One', studentId: '001' },
  };
  const beforeDeadline = await callResolveMissing({
    ...base,
    body: { assignmentId: 'a1', studentUid: 's1', reason: 'No submission', confirm: true, decision: 'not_submitted_zero' },
    now: Date.parse('2026-02-01T00:00:00Z'),
  });
  assert.equal(beforeDeadline.response.status, 409);
  assert.match(String(beforeDeadline.data.error), /after the assignment deadline/);

  const missingReason = await callResolveMissing({
    ...base,
    assignment: { ...base.assignment, dueAt: '2026-01-01T00:00:00Z' },
    body: { assignmentId: 'a1', studentUid: 's1', reason: '   ', confirm: true, decision: 'not_submitted_zero' },
  });
  assert.equal(missingReason.response.status, 400);
  assert.match(String(missingReason.data.error), /Reason is required|reason/i);
});

test('missing-submission resolve endpoint persists auditable resolution and supports correction', async () => {
  const args = {
    profile: { uid: 't1', role: 'Teacher', department: 'BSc in CSE' },
    course: { id: 'c1', code: 'CSE101', title: 'Intro', department: 'BSc in CSE', semester: '1st Semester', teacherUid: 't1' },
    assignment: { id: 'a1', courseId: 'c1', dueAt: '2026-01-01T00:00:00Z', department: 'BSc in CSE', title: 'A1' },
    enrollment: { id: 'c1_s1', courseId: 'c1', studentUid: 's1', status: 'approved', department: 'BSc in CSE', semester: '1st Semester', studentId: '001', studentName: 'S One' },
    student: { uid: 's1', role: 'Student', department: 'BSc in CSE', semester: '1st Semester', name: 'S One', studentId: '001' },
    body: { assignmentId: 'a1', studentUid: 's1', reason: 'Did not submit before deadline', confirm: true, decision: 'not_submitted_zero' },
  };
  const created = await callResolveMissing(args);
  assert.equal(created.response.status, 200);
  assert.equal(created.data.success, true);
  const write = created.calls.find((c) => c.method === 'PATCH' && c.url.includes('/documents/assignmentMissingResolutions/a1_s1'));
  assert.ok(write, 'resolution write expected');
  assert.equal(write.body.fields.decision.stringValue, 'not_submitted_zero');
  assert.equal(write.body.fields.marks.integerValue ?? write.body.fields.marks.doubleValue, '0');
  assert.equal(write.body.fields.reason.stringValue, 'Did not submit before deadline');
  assert.equal(write.body.fields.resolvedBy.stringValue, 't1');
  assert.ok(write.body.fields.resolvedAt);
  const audit = created.calls.find((c) => c.method === 'PATCH' && c.url.includes('/documents/auditLogs/audit-uuid-1'));
  assert.ok(audit);
  assert.equal(audit.body.fields.action.stringValue, 'RESOLVE_MISSING_ASSIGNMENT');

  const corrected = await callResolveMissing({
    ...args,
    existingResolution: { id: 'a1_s1', assignmentId: 'a1', studentUid: 's1', decision: 'not_submitted_zero', reason: 'Old reason', resolvedBy: 't1', resolvedAt: '2026-01-02T00:00:00Z' },
    body: { assignmentId: 'a1', studentUid: 's1', reason: 'Corrected reason', confirm: true, decision: 'not_submitted_zero' },
  });
  assert.equal(corrected.response.status, 200);
  const correctionAudit = corrected.calls.find((c) => c.method === 'PATCH' && c.url.includes('/documents/auditLogs/audit-uuid-1'));
  assert.equal(correctionAudit.body.fields.action.stringValue, 'CORRECT_MISSING_ASSIGNMENT_RESOLUTION');
});

test('missing-submission resolve endpoint blocks when submission exists; locked component returns auditable saved+revision-required response', async () => {
  const base = {
    profile: { uid: 't1', role: 'Teacher', department: 'BSc in CSE' },
    course: { id: 'c1', code: 'CSE101', title: 'Intro', department: 'BSc in CSE', semester: '1st Semester', teacherUid: 't1' },
    assignment: { id: 'a1', courseId: 'c1', dueAt: '2026-01-01T00:00:00Z', department: 'BSc in CSE' },
    enrollment: { id: 'c1_s1', courseId: 'c1', studentUid: 's1', status: 'approved', department: 'BSc in CSE', semester: '1st Semester' },
    student: { uid: 's1', role: 'Student', department: 'BSc in CSE', semester: '1st Semester', name: 'S One', studentId: '001' },
    body: { assignmentId: 'a1', studentUid: 's1', reason: 'No submission', confirm: true, decision: 'not_submitted_zero' },
  };
  const hasSubmission = await callResolveMissing({ ...base, existingSubmissions: [{ id: 'sub1', userId: 's1', status: 'submitted' }] });
  assert.equal(hasSubmission.response.status, 409);
  assert.match(String(hasSubmission.data.error), /submission exists/i);

  const locked = await callResolveMissing({ ...base, lockedComponent: { id: 'c1_assignment', status: 'pending_review' } });
  assert.equal(locked.response.status, 200);
  assert.equal(locked.data.componentLocked, true);
  assert.equal(locked.data.requiresRevisionResync, true);
  assert.match(String(locked.data.message), /revision/i);
  assert.ok(locked.calls.some((c) => c.method === 'PATCH' && c.url.includes('/documents/assignmentMissingResolutions/a1_s1')));
  assert.ok(!locked.calls.some((c) => ['PATCH', 'DELETE'].includes(c.method) && c.url.includes('/documents/publishedComponentMarks/')));
  assert.ok(!locked.calls.some((c) => ['PATCH', 'DELETE'].includes(c.method) && c.url.includes('/documents/results/')));
});
