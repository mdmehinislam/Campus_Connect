
import { GRADE_SCALE, gradeFor } from './grade_scale.js';

const ASSESSMENT_TYPES = new Set([
  'attendance',
  'quiz',
  'assignment',
  'presentation',
  'midterm',
  'final',
  'practical',
  'lab',
  'custom'
]);

// Fixed 100-mark structure:
// Final 40 + Midterm 30 + Attendance 5 + Assignment 10 + CT 10 + Presentation 5.
const FIXED_WEIGHTS = {
  final: 40,
  midterm: 30,
  attendance: 5,
  assignment: 10,
  ct: 10,
  presentation: 5
};

// The six canonical components of the universal 100-mark structure.
// componentKey -> display title, maximum marks and weight (they are equal
// because every component contributes its own maximum to the 100 total).
export const COMPONENT_DEFINITIONS = {
  attendance: { title: 'Attendance', maxMarks: 5, weightage: 5 },
  ct: { title: 'CT', maxMarks: 10, weightage: 10 },
  midterm: { title: 'Midterm', maxMarks: 30, weightage: 30 },
  final: { title: 'Final', maxMarks: 40, weightage: 40 },
  assignment: { title: 'Assignment', maxMarks: 10, weightage: 10 },
  presentation: { title: 'Presentation', maxMarks: 5, weightage: 5 }
};

export const COMPONENT_ORDER = [
  'attendance',
  'ct',
  'midterm',
  'final',
  'assignment',
  'presentation'
];

export const COMPONENT_SUBMIT_ROLES = Object.freeze(['Teacher']);
export const ATTENDANCE_SYNC_ROLES = Object.freeze([
  'Teacher',
  'Program Coordinator',
  'Department Admin',
  'Super Admin'
]);

export const COMPONENT_STATUS = {
  DRAFT: 'draft',
  PENDING_REVIEW: 'pending_review',
  APPROVED: 'approved',
  PUBLISHED: 'published',
  REVISION_REQUIRED: 'revision_required'
};

const LOCKED_COMPONENT_STATUSES = new Set([
  COMPONENT_STATUS.PENDING_REVIEW,
  COMPONENT_STATUS.APPROVED,
  COMPONENT_STATUS.PUBLISHED
]);

function normalizeAssessmentTitle(value) {
  return String(value || '')
    .toLowerCase()
    .replace(/[^a-z0-9]/g, '');
}

export function fixedWeightFor(assessment) {
  const type = String(assessment?.type || '').toLowerCase();
  const title = normalizeAssessmentTitle(assessment?.title);

  if (type === 'final') return FIXED_WEIGHTS.final;
  if (type === 'midterm') return FIXED_WEIGHTS.midterm;
  if (type === 'attendance') return FIXED_WEIGHTS.attendance;
  if (type === 'assignment') return FIXED_WEIGHTS.assignment;
  if (type === 'presentation') return FIXED_WEIGHTS.presentation;

  if (type === 'quiz') {
    // Canonical single CT (10%). Accept legacy CT names as CT.
    if (['ct', 'ct1', 'ct2', 'classtest', 'classtest1', 'classtest2', 'classtest01', 'classtest02', 'quiz1', 'quiz2'].includes(title) || title.startsWith('ct') || title.includes('classtest') || title.includes('quiz')) {
      return FIXED_WEIGHTS.ct;
    }
  }

  return null;
}

export function attendanceMarkForPercent(percent, totalClasses = 0) {
  // No attendance records recorded yet: do not treat as 0% attendance.
  if (!Number.isFinite(totalClasses) || totalClasses <= 0) {
    return { score: 0, markStatus: 'incomplete' };
  }

  if (!Number.isFinite(percent) || percent <= 0) {
    // 0% recorded attendance is an explicit 0 mark.
    return { score: 0, markStatus: 'present' };
  }
  if (percent >= 80) return { score: 5, markStatus: 'present' };
  if (percent >= 70) return { score: 4, markStatus: 'present' };
  // 1% to below 70% earns the minimum attendance mark.
  return { score: 3, markStatus: 'present' };
}

/**
 * Resolve which canonical component an assessment belongs to.
 * Returns one of COMPONENT_ORDER or null for unsupported/extra assessments.
 */
export function componentKeyForAssessment(assessment) {
  const type = String(assessment?.type || '').toLowerCase();
  const title = normalizeAssessmentTitle(assessment?.title);

  if (type === 'attendance') return 'attendance';
  if (type === 'assignment') return 'assignment';
  if (type === 'presentation') return 'presentation';
  if (type === 'midterm') return 'midterm';
  if (type === 'final') return 'final';

  if (type === 'quiz') {
    const isCt =
      [
        'ct',
        'ct1',
        'ct2',
        'classtest',
        'classtest1',
        'classtest2',
        'classtest01',
        'classtest02',
        'quiz1',
        'quiz2',
        'classquiz'
      ].includes(title) ||
      title.startsWith('ct') ||
      title.includes('classtest') ||
      title.includes('quiz');

    if (isCt) return 'ct';
  }

  return null;
}

const isCancelledAttendance = record =>
  record?.classCancelled === true ||
  record?.isCancelled === true ||
  ['cancelled', 'canceled'].includes(
    String(record?.attendanceStatus || '').trim().toLowerCase()
  );

const isAttendedAttendance = record => {
  const status = String(record?.attendanceStatus || '').trim().toLowerCase();
  return (
    record?.isPresent === true ||
    status === 'present' ||
    status === 'late'
  );
};

/**
 * Attendance is measured against distinct held class sessions, not against
 * the number of records a particular student happens to have.
 * Cancelled classes are excluded from the denominator.
 */
export function attendanceSummary(records = []) {
  const heldSessions = new Set();
  const attendedByUid = new Map();

  for (const record of records) {
    if (!record || isCancelledAttendance(record)) continue;

    const date = String(record.date || '').trim();
    if (!date) continue;

    heldSessions.add(date);

    const studentUid = String(record.studentUid || '').trim();
    if (!studentUid) continue;

    if (!attendedByUid.has(studentUid)) {
      attendedByUid.set(studentUid, new Set());
    }

    if (isAttendedAttendance(record)) {
      attendedByUid.get(studentUid).add(date);
    }
  }

  return { heldSessions, attendedByUid };
}

/**
 * Ratio-based assignment aggregation:
 *   (obtained across graded assignments / possible across graded assignments)
 *
 * A missing submission, an ungraded submission, or a future-due assignment
 * marks the component incomplete. It must never silently become zero.
 *
 * Explicit teacher-confirmed "not submitted / 0 marks" resolutions are
 * accepted only when a matching resolution record exists for the same
 * assignment+student and the assignment deadline has passed. The record is
 * auditable and never auto-created.
 */
export function aggregateAssignmentMarks({
  assignments = [],
  submissionsByAssignment = new Map(),
  missingResolutionsByAssignment = new Map(),
  studentUid,
  now = Date.now()
}) {
  let obtained = 0;
  let maximum = 0;
  let gradedCount = 0;
  let incomplete = false;
  const incompleteReasons = [];

  for (const assignment of assignments) {
    const maxMarks = Number(assignment.maxMarks);
    const dueTime = Date.parse(assignment.dueAt || '');
    const title = assignment.title || assignment.id || 'Assignment';

    if (
      !Number.isFinite(maxMarks) ||
      maxMarks <= 0 ||
      !Number.isFinite(dueTime)
    ) {
      throw httpError(
        `Invalid assignment configuration: ${title}.`,
        409
      );
    }

    const submissions = submissionsByAssignment.get(assignment.id) || [];
    // Accept either userId or studentUid to avoid missing legitimately graded
    // submissions saved with the alternate field name.
    const studentSubmissions = submissions.filter((submission) => {
      const submissionUid = String(
        submission.userId || submission.studentUid || ''
      ).trim();
      return submissionUid === studentUid;
    });

    if (studentSubmissions.length > 1) {
      throw httpError(
        `Duplicate submissions found for ${title}.`,
        409
      );
    }

    const submission = studentSubmissions[0];

    if (dueTime > now) {
      incomplete = true;
      incompleteReasons.push(`${title}: not due yet`);
      continue;
    }

    if (!submission) {
      const resolutions = missingResolutionsByAssignment.get(assignment.id) || [];
      const resolution = resolutions.find((item) => {
        const uid = String(item.studentUid || item.userId || '').trim();
        return uid === studentUid;
      });

      if (
        resolution &&
        resolution.decision === 'not_submitted_zero' &&
        String(resolution.reason || '').trim()
      ) {
        // Explicit teacher decision after deadline: counts as 0 for this assignment.
        maximum += maxMarks;
        gradedCount += 1;
        continue;
      }

      incomplete = true;
      incompleteReasons.push(`${title}: no submission/grade record`);
      continue;
    }

    if (submission.status !== 'graded') {
      incomplete = true;
      incompleteReasons.push(`${title}: submitted but not graded`);
      continue;
    }

    const marks = Number(submission.marks);

    if (
      !Number.isFinite(marks) ||
      marks < 0 ||
      marks > maxMarks
    ) {
      throw httpError(
        `Invalid graded marks for ${title}.`,
        409
      );
    }

    obtained += marks;
    maximum += maxMarks;
    gradedCount += 1;
  }

  if (gradedCount === 0) {
    incomplete = true;
    if (!incompleteReasons.length) {
      incompleteReasons.push('no graded assignments found');
    }
  }

  return {
    obtained,
    maximum,
    incomplete,
    percentage:
      incomplete || maximum <= 0
        ? null
        : Math.round((obtained / maximum) * 10000) / 100,
    incompleteReasons
  };
}

/**
 * Build the Firestore writes for a component publication batch.
 *
 * For batches that fit within the Firestore transaction write limit together
 * with the component status write, the marks and the component status are
 * committed in a single transaction. Larger batches cannot be committed as one
 * transaction, so the caller must reject them before writing anything.
 */
export function buildComponentPublishWrites({
  course,
  componentKey,
  definition,
  students,
  version,
  actor,
}) {
  const courseId = String(course?.id || course?.courseId || '');
  const markWrites = students.map(student => ({
    collection: 'publishedComponentMarks',
    id: `${courseId}_${componentKey}_${student.studentUid}`,
    data: {
      courseId,
      courseCode: course.code || '',
      courseTitle: course.title || '',
      department: course.department,
      semester: course.semester,
      studentUid: student.studentUid,
      studentId: student.studentId || '',
      studentName: student.studentName || '',
      componentKey,
      title: definition.title,
      marks: Number(student.marks),
      maxMarks: definition.maxMarks,
      weightage: definition.weightage,
      markStatus: student.markStatus || 'present',
      ...(student.attendancePercent != null
        ? {
            attendancePercent: Number(student.attendancePercent),
            attendanceClasses: Number(student.attendanceClasses || 0),
          }
        : {}),
      version,
      status: COMPONENT_STATUS.PUBLISHED,
      publishedBy: actor?.uid || '',
      publishedAt: { __serverTimestamp: true },
      updatedBy: actor?.uid || '',
      updatedAt: { __serverTimestamp: true },
    },
  }));

  const atomicallyIncludeStatus =
    markWrites.length + 1 <= MAX_FIRESTORE_COMMIT_WRITES;

  const writes = atomicallyIncludeStatus
    ? [
        ...markWrites,
        {
          collection: 'gradeComponents',
          id: componentDocId(courseId, componentKey),
          data: {
            status: COMPONENT_STATUS.PUBLISHED,
            publishedBy: actor?.uid || '',
            publishedAt: { __serverTimestamp: true },
            updatedBy: actor?.uid || '',
            updatedAt: { __serverTimestamp: true },
          },
        },
      ]
    : markWrites;

  return { writes, markWrites, atomicallyIncludeStatus };
}

async function stableDocumentId(prefix, value) {
  const digest = await crypto.subtle.digest(
    'SHA-256',
    new TextEncoder().encode(String(value))
  );

  const hash = Array.from(new Uint8Array(digest))
    .map(byte => byte.toString(16).padStart(2, '0'))
    .join('');

  return `${prefix}_${hash}`;
}

const STUDENT_ROLES = new Set([
  'Student',
  'Class Representative (CR)',
  'CR'
]);

export const MAX_FIRESTORE_COMMIT_WRITES = 500;

const ADMIN_ROLES = new Set([
  'Program Coordinator',
  'Department Admin', // Legacy profiles remain authorized until migration.
  'Super Admin'
]);

const isProgramCoordinatorRole = (role) =>
  role === 'Program Coordinator' || role === 'Department Admin';

const DEPARTMENT_CANONICAL = new Map([
  ['bsc in cse', 'BSc in CSE'],
  ['cse', 'BSc in CSE'],
  ['bsc in eee', 'BSc in EEE'],
  ['bba', 'BBA'],
  ['bsc in civil', 'BSc in Civil'],
  ['bsc in textile', 'BSc in Textile'],
  ['llb', 'LLB'],
  ['ba in english', 'BA in English']
]);

const ALLOWED_SEMESTERS = new Set([
  '1st Semester',
  '2nd Semester',
  '3rd Semester',
  '4th Semester',
  '5th Semester',
  '6th Semester',
  '7th Semester',
  '8th Semester'
]);

let cachedAccessToken = null;
let cachedAccessTokenExpiresAt = 0;
let accessTokenPromise = null;

const sameDepartment = (left, right) => {
  const a = String(left || '').trim().toLowerCase();
  const b = String(right || '').trim().toLowerCase();

  return (
    (
      ['cse', 'bsc in cse'].includes(a) &&
      ['cse', 'bsc in cse'].includes(b)
    ) || a === b
  );
};

const json = (data, status = 200, headers = {}) =>
  new Response(JSON.stringify(data), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      ...headers
    }
  });

const fail = (message, status = 400) =>
  json({ success: false, error: message }, status);

const b64url = (input) =>
  btoa(String.fromCharCode(...new Uint8Array(input)))
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');

const encodeText = (value) =>
  b64url(new TextEncoder().encode(value));

function httpError(message, status = 400) {
  return Object.assign(new Error(message), { status });
}

function toFirestore(value) {
  if (value === null || value === undefined) {
    return { nullValue: null };
  }

  if (typeof value === 'string') {
    return { stringValue: value };
  }

  if (typeof value === 'boolean') {
    return { booleanValue: value };
  }

  if (typeof value === 'number') {
    if (!Number.isFinite(value)) {
      throw new Error('Invalid numeric Firestore value.');
    }

    return Number.isInteger(value)
      ? { integerValue: String(value) }
      : { doubleValue: value };
  }

  if (Array.isArray(value)) {
    return {
      arrayValue: {
        values: value.map(toFirestore)
      }
    };
  }

  if (typeof value === 'object') {
    if (value.__serverTimestamp) {
      return {
        timestampValue: new Date().toISOString()
      };
    }

    const fields = {};

    for (const [key, item] of Object.entries(value)) {
      fields[key] = toFirestore(item);
    }

    return { mapValue: { fields } };
  }

  return { nullValue: null };
}

function fromFirestore(value) {
  if (!value || typeof value !== 'object') {
    return null;
  }

  if ('stringValue' in value) {
    return value.stringValue;
  }

  if ('integerValue' in value) {
    return Number(value.integerValue);
  }

  if ('doubleValue' in value) {
    return value.doubleValue;
  }

  if ('booleanValue' in value) {
    return value.booleanValue;
  }

  if ('timestampValue' in value) {
    return value.timestampValue;
  }

  if ('nullValue' in value) {
    return null;
  }

  if ('arrayValue' in value) {
    return (value.arrayValue.values || []).map(fromFirestore);
  }

  if ('mapValue' in value) {
    return fromFields(value.mapValue.fields || {});
  }

  return null;
}

function fromFields(fields = {}) {
  return Object.fromEntries(
    Object.entries(fields).map(([key, value]) => [
      key,
      fromFirestore(value)
    ])
  );
}

function toFields(data) {
  return Object.fromEntries(
    Object.entries(data).map(([key, value]) => [
      key,
      toFirestore(value)
    ])
  );
}

async function serviceAccessToken(env) {
  if (
    cachedAccessToken &&
    Date.now() < cachedAccessTokenExpiresAt - 60000
  ) {
    return cachedAccessToken;
  }

  if (accessTokenPromise) {
    return accessTokenPromise;
  }

  accessTokenPromise = (async () => {
    if (!env.FIREBASE_SERVICE_ACCOUNT_JSON) {
      throw new Error('Firebase service account is not configured.');
    }

    const account = JSON.parse(
      env.FIREBASE_SERVICE_ACCOUNT_JSON
    );

    const now = Math.floor(Date.now() / 1000);

    const header = encodeText(JSON.stringify({
      alg: 'RS256',
      typ: 'JWT'
    }));

    const claims = encodeText(JSON.stringify({
      iss: account.client_email,
      scope: 'https://www.googleapis.com/auth/datastore',
      aud: 'https://oauth2.googleapis.com/token',
      iat: now,
      exp: now + 3500
    }));

    const unsigned = `${header}.${claims}`;

    const pem = account.private_key.replace(
      /-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g,
      ''
    );

    const binary = Uint8Array.from(
      atob(pem),
      c => c.charCodeAt(0)
    );

    const key = await crypto.subtle.importKey(
      'pkcs8',
      binary,
      {
        name: 'RSASSA-PKCS1-v1_5',
        hash: 'SHA-256'
      },
      false,
      ['sign']
    );

    const signature = await crypto.subtle.sign(
      'RSASSA-PKCS1-v1_5',
      key,
      new TextEncoder().encode(unsigned)
    );

    const assertion = `${unsigned}.${b64url(signature)}`;

    const response = await fetch(
      'https://oauth2.googleapis.com/token',
      {
        method: 'POST',
        headers: {
          'content-type': 'application/x-www-form-urlencoded'
        },
        body: new URLSearchParams({
          grant_type:
            'urn:ietf:params:oauth:grant-type:jwt-bearer',
          assertion
        })
      }
    );

    const result = await response.json();

    if (!response.ok || !result.access_token) {
      throw new Error(
        'Google service authorization failed.'
      );
    }

    cachedAccessToken = result.access_token;

    cachedAccessTokenExpiresAt =
      Date.now() +
      Number(result.expires_in || 3600) * 1000;

    return cachedAccessToken;
  })();

  try {
    return await accessTokenPromise;
  } finally {
    accessTokenPromise = null;
  }
}

async function verifyFirebaseUser(request, env) {
  if (!env.FIREBASE_API_KEY) {
    throw new Error('Firebase API key is not configured.');
  }

  const token = request.headers
    .get('authorization')
    ?.replace(/^Bearer\s+/i, '')
    .trim();

  if (!token) {
    throw httpError('Authentication required.', 401);
  }

  const response = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${env.FIREBASE_API_KEY}`,
    {
      method: 'POST',
      headers: {
        'content-type': 'application/json'
      },
      body: JSON.stringify({
        idToken: token
      })
    }
  );

  const body = await response.json().catch(() => ({}));
  const firebaseUser = body.users?.[0];

  if (
    !response.ok ||
    !firebaseUser ||
    firebaseUser.disabled
  ) {
    throw httpError(
      'Invalid or expired Firebase session.',
      401
    );
  }

  return {
    uid: firebaseUser.localId,
    email: firebaseUser.email || ''
  };
}

async function firestore(env, path, options = {}) {
  if (!env.FIREBASE_PROJECT_ID) {
    throw new Error('Firebase project ID is not configured.');
  }

  const token = await serviceAccessToken(env);

  const url =
    `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents${path}`;

  const response = await fetch(url, {
    ...options,
    headers: {
      authorization: `Bearer ${token}`,
      'content-type': 'application/json',
      ...(options.headers || {})
    }
  });

  const result = response.status === 204
    ? null
    : await response.json().catch(() => null);

  if (!response.ok) {
    const message =
      result?.error?.message ||
      'Firestore request failed.';

    const status =
      response.status === 404 ? 404 :
      (response.status === 409 || response.status === 412) ? 409 :
      502;

    throw httpError(message, status);
  }

  return result;
}

async function getDoc(env, collection, id) {
  try {
    const document = await firestore(
      env,
      `/${collection}/${encodeURIComponent(id)}`
    );

    return {
      ...fromFields(document.fields || {}),
      id
    };
  } catch (error) {
    if (error.status === 404) {
      return null;
    }

    throw error;
  }
}

async function getDocWithMeta(env, collection, id) {
  try {
    const document = await firestore(
      env,
      `/${collection}/${encodeURIComponent(id)}`
    );

    return {
      data: {
        ...fromFields(document.fields || {}),
        id
      },
      updateTime: document.updateTime || null
    };
  } catch (error) {
    if (error.status === 404) {
      return null;
    }

    throw error;
  }
}

async function queryDocs(env, collection, filters = []) {
  const structuredQuery = {
    from: [{ collectionId: collection }]
  };

  if (filters.length === 1) {
    structuredQuery.where = {
      fieldFilter: filters[0]
    };
  } else if (filters.length > 1) {
    structuredQuery.where = {
      compositeFilter: {
        op: 'AND',
        filters: filters.map(fieldFilter => ({
          fieldFilter
        }))
      }
    };
  }

  const rows = await firestore(
    env,
    ':runQuery',
    {
      method: 'POST',
      body: JSON.stringify({
        structuredQuery
      })
    }
  );

  return (rows || [])
    .filter(row => row.document)
    .map(row => ({
      ...fromFields(row.document.fields || {}),
      id: row.document.name.split('/').pop()
    }));
}

const eq = (field, value) => ({
  field: {
    fieldPath: field
  },
  op: 'EQUAL',
  value: toFirestore(value)
});

const oneOf = (field, values) => ({
  field: {
    fieldPath: field
  },
  op: 'IN',
  value: {
    arrayValue: {
      values: values.map(toFirestore)
    }
  }
});

function departmentFilter(field, department) {
  const normalized = String(department || '')
    .trim()
    .toLowerCase();

  if (['cse', 'bsc in cse'].includes(normalized)) {
    return oneOf(field, [
      'CSE',
      'BSc in CSE',
      'cse',
      'bsc in cse'
    ]);
  }

  return eq(field, String(department || '').trim());
}

async function putDoc(env, collection, id, data) {
  const fields = toFields(data);

  const mask = Object.keys(fields)
    .map(
      key =>
        `updateMask.fieldPaths=${encodeURIComponent(key)}`
    )
    .join('&');

  await firestore(
    env,
    `/${collection}/${encodeURIComponent(id)}?${mask}`,
    {
      method: 'PATCH',
      body: JSON.stringify({ fields })
    }
  );
}

/**
 * Conditional write used to make publication idempotent. If another request
 * changed the document since it was read, Firestore rejects the update and
 * the caller can treat it as a concurrent publication.
 */
async function putDocWithPrecondition(
  env,
  collection,
  id,
  data,
  updateTime
) {
  const fields = toFields(data);
  const mask = Object.keys(fields)
    .map(key => `updateMask.fieldPaths=${encodeURIComponent(key)}`)
    .join('&');
  const precondition = updateTime
    ? `&currentDocument.updateTime=${encodeURIComponent(updateTime)}`
    : '';

  await firestore(
    env,
    `/${collection}/${encodeURIComponent(id)}?${mask}${precondition}`,
    {
      method: 'PATCH',
      body: JSON.stringify({ fields })
    }
  );
}

async function commitDocs(env, writes) {
  if (!writes.length) {
    return;
  }

  // Firestore transactions accept up to 500 writes; keep the batch size at or
  // below that so a batch of component marks is applied in a single atomic
  // commit whenever possible.
  const token = await serviceAccessToken(env);

  for (
    let offset = 0;
    offset < writes.length;
    offset += MAX_FIRESTORE_COMMIT_WRITES
  ) {
    const batch = writes.slice(offset, offset + MAX_FIRESTORE_COMMIT_WRITES);

    const body = {
      writes: batch.map(({ collection, id, data }) => ({
        update: {
          name:
            `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${collection}/${id}`,
          fields: toFields(data)
        },
        updateMask: {
          fieldPaths: Object.keys(data)
        }
      }))
    };

    const response = await fetch(
      `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents:commit`,
      {
        method: 'POST',
        headers: {
          authorization: `Bearer ${token}`,
          'content-type': 'application/json'
        },
        body: JSON.stringify(body)
      }
    );

    if (!response.ok) {
      throw new Error(
        'Could not save the grade transaction.'
      );
    }
  }
}

async function profileFor(env, uid) {
  const profile = await getDoc(env, 'users', uid);

  if (!profile) {
    throw httpError(
      'Account profile not found.',
      403
    );
  }

  return profile;
}

function requireRole(profile, roles) {
  const allowed = roles instanceof Set
    ? roles.has(profile.role)
    : Array.isArray(roles)
      ? roles.includes(profile.role)
      : false;

  if (!allowed) {
    throw httpError(
      'You are not allowed to perform this action.',
      403
    );
  }
}

async function assignedCourse(
  env,
  profile,
  courseId,
  allowAdmins = true
) {
  const course = await getDoc(
    env,
    'courses',
    courseId
  );

  if (!course) {
    throw httpError('Course not found.', 404);
  }

  const isTeacher =
    profile.role === 'Teacher' &&
    course.teacherUid === profile.uid;

  const isAdmin =
    allowAdmins &&
    ADMIN_ROLES.has(profile.role) &&
    (
      profile.role === 'Super Admin' ||
      sameDepartment(
        profile.department,
        course.department
      )
    );

  if (!isTeacher && !isAdmin) {
    throw httpError(
      'This course is not assigned to your account.',
      403
    );
  }

  return course;
}

async function activeGradeScale(env) {
  const settings = await getDoc(
    env,
    'gradeSettings',
    'default'
  );

  return Array.isArray(settings?.scale) &&
    settings.scale.length
    ? settings.scale
    : GRADE_SCALE;
}

function validateText(value, label, max = 120) {
  const text = String(value ?? '').trim();

  if (!text || text.length > max) {
    throw httpError(`${label} is required (maximum ${max} characters).`, 400);
  }

  return text;
}

async function writeAudit(
  env,
  actor,
  action,
  details = {}
) {
  const id = crypto.randomUUID();

  await putDoc(
    env,
    'auditLogs',
    id,
    {
      action,
      actorUid: actor.uid,
      actorRole: actor.role,
      department: actor.department || '',
      createdAt: { __serverTimestamp: true },
      ...details
    }
  );
}

function validateAssessment(assessment) {
  const maxMarks = Number(assessment.maxMarks);
  const weightage = Number(assessment.weightage);

  if (
    !Number.isFinite(maxMarks) ||
    maxMarks <= 0 ||
    maxMarks > 1000
  ) {
    throw httpError(`Invalid maximum marks in assessment ${assessment.title || assessment.id}.`, 409);
  }

  if (
    !Number.isFinite(weightage) ||
    weightage <= 0 ||
    weightage > 100
  ) {
    throw httpError(`Invalid weightage in assessment ${assessment.title || assessment.id}.`, 409);
  }

  const expected = fixedWeightFor(assessment);

  if (expected == null) {
    throw httpError(
      `Unsupported assessment "${assessment.title || assessment.id}". Use Final, Midterm, Attendance, Assignment, CT, or Presentation.`,
      409
    );
  }

  if (Math.abs(weightage - expected) > 0.01) {
    throw httpError(
      `${assessment.title || assessment.id} must use the fixed ${expected}% weight.`,
      409
    );
  }

  return {
    maxMarks,
    weightage,
    expected
  };
}

// =====================================================
// COMPONENT-WISE GRADE WORKFLOW HELPERS
// =====================================================

function componentDocId(courseId, componentKey) {
  return `${courseId}_${componentKey}`;
}

function componentKeyOrThrow(value) {
  const key = String(value || '').trim().toLowerCase();
  if (!COMPONENT_ORDER.includes(key)) {
    throw httpError('Unknown grade component.', 400);
  }
  return key;
}

export function getAttendanceMetadataRepairPlan({ course, assessment }) {
  const issues = [];
  if (!assessment) {
    return { ok: false, issues: ['missing assessment'], needsRepair: false, changedFields: [], current: {}, expected: {} };
  }
  if (String(assessment.courseId || '') !== String(course?.id || '')) {
    issues.push('courseId mismatch');
  }
  if (String(assessment.type || '').toLowerCase() !== 'attendance') {
    issues.push('type mismatch');
  }
  if (assessment.status !== 'active') {
    issues.push(`status=${String(assessment.status ?? 'missing')}`);
  }
  if (Number(assessment.maxMarks) !== FIXED_WEIGHTS.attendance) {
    issues.push(`maxMarks=${String(assessment.maxMarks ?? 'missing')}`);
  }
  if (Number(assessment.weightage) !== FIXED_WEIGHTS.attendance) {
    issues.push(`weightage=${String(assessment.weightage ?? 'missing')}`);
  }

  const expected = {
    department: String(course?.department || ''),
    semester: String(course?.semester || ''),
    courseCode: String(course?.code || ''),
    courseTitle: String(course?.title || course?.name || ''),
    // Ownership rule: only adopt course.teacherUid when it is a non-empty value.
    teacherUid: String(course?.teacherUid || '').trim()
      ? String(course?.teacherUid || '')
      : String(assessment.teacherUid || ''),
  };

  const repairableFields = ['department', 'semester', 'courseCode', 'courseTitle', 'teacherUid'];
  const changedFields = [];
  const current = {};
  const patch = {};
  for (const field of repairableFields) {
    current[field] = assessment[field] ?? '';
    const expectedValue = expected[field] ?? '';
    const differs = field === 'department'
      ? !sameDepartment(assessment[field], expectedValue)
      : String(assessment[field] ?? '') !== String(expectedValue);
    if (differs) {
      changedFields.push(field);
      patch[field] = expectedValue;
    }
  }

  return {
    ok: issues.length === 0,
    issues,
    needsRepair: issues.length === 0 && changedFields.length > 0,
    changedFields,
    current,
    expected,
    patch,
  };
}

function componentDefinitionFor(componentKey) {
  const definition = COMPONENT_DEFINITIONS[componentKey];
  if (!definition) {
    throw httpError('Unknown grade component.', 400);
  }
  return definition;
}

async function componentAssessmentsFor(env, courseId, componentKey) {
  const all = await queryDocs(env, 'assessments', [eq('courseId', courseId)]);
  let candidates = all.filter(
    item =>
      item.status === 'active' &&
      componentKeyForAssessment(item) === componentKey
  );

  if (componentKey === 'assignment') {
    const combined = candidates.filter(
      item => item.assessmentKey === 'combined_assignments_v1'
    );
    if (combined.length) candidates = combined;
  }

  if (candidates.length > 1) {
    throw httpError(
      `Multiple ${componentDefinitionFor(componentKey).title} assessments exist for this course. Resolve duplicates before submitting.`,
      409
    );
  }

  return candidates[0] || null;
}

async function lockedComponentForAssessment(env, assessment) {
  const componentKey = componentKeyForAssessment(assessment);
  if (!componentKey) return null;

  const record = await getDoc(
    env,
    'gradeComponents',
    componentDocId(assessment.courseId, componentKey)
  );

  return record && LOCKED_COMPONENT_STATUSES.has(record.status)
    ? record
    : null;
}

function normalizedComponentMark(rawMark, assessmentMaxMarks, componentMaxMarks) {
  const ratio = Number(rawMark) / Number(assessmentMaxMarks);
  if (!Number.isFinite(ratio)) {
    throw httpError('Invalid marks found. Please review marks before submitting.', 409);
  }
  return Math.round(ratio * componentMaxMarks * 100) / 100;
}

async function finalizeCourseIfReady(env, course) {
  const components = await queryDocs(env, 'gradeComponents', [
    eq('courseId', course.id)
  ]);
  const byKey = new Map(
    components.map(component => [component.componentKey, component])
  );
  const missing = COMPONENT_ORDER.filter(
    key => byKey.get(key)?.status !== COMPONENT_STATUS.PUBLISHED
  );

  if (missing.length) {
    return { finalized: false, missing };
  }

  const [enrollments, publishedMarks, gradeScale] = await Promise.all([
    queryDocs(env, 'courseEnrollments', [
      eq('courseId', course.id),
      eq('status', 'approved')
    ]),
    queryDocs(env, 'publishedComponentMarks', [eq('courseId', course.id)]),
    activeGradeScale(env)
  ]);

  const marksByStudent = new Map();
  for (const mark of publishedMarks) {
    if (mark.status !== COMPONENT_STATUS.PUBLISHED) continue;
    if (!mark.studentUid || !mark.componentKey) continue;
    if (!marksByStudent.has(mark.studentUid)) {
      marksByStudent.set(mark.studentUid, new Map());
    }
    marksByStudent.get(mark.studentUid).set(mark.componentKey, mark);
  }

  const writes = [];
  let skipped = 0;

  for (const enrollment of enrollments) {
    const studentUid = enrollment.studentUid;
    const studentMarks = marksByStudent.get(studentUid);

    const complete =
      studentUid &&
      studentMarks &&
      COMPONENT_ORDER.every(key => studentMarks.has(key));

    if (!complete) {
      skipped += 1;
      continue;
    }

    const componentsForStudent = COMPONENT_ORDER.map(key => {
      const definition = COMPONENT_DEFINITIONS[key];
      const mark = studentMarks.get(key);
      return {
        componentKey: key,
        title: definition.title,
        type: key,
        marks: Number(mark.marks) || 0,
        maxMarks: definition.maxMarks,
        weightage: definition.weightage,
        markStatus: mark.markStatus || 'present'
      };
    });

    const percentage =
      Math.round(
        componentsForStudent.reduce(
          (sum, component) => sum + Number(component.marks || 0),
          0
        ) * 100
      ) / 100;

    const grade = gradeFor(percentage, gradeScale);

    const scoreFor = key => {
      const component = componentsForStudent.find(item => item.componentKey === key);
      return Number(component?.marks ?? 0);
    };

    writes.push({
      collection: 'results',
      id: `${course.id}_${studentUid}`,
      data: {
        studentUid,
        studentId: enrollment.studentId || '',
        studentName: enrollment.studentName || enrollment.name || '',
        department: course.department,
        semester: course.semester,
        courseId: course.id,
        courseCode: course.code || '',
        courseTitle: course.title || '',
        credits: Number(course.credits || 3),
        totalMarks: percentage,
        maxMarks: 100,
        percentage,
        letterGrade: grade.letter,
        gradePoint: grade.point,
        gradeScaleSnapshot: gradeScale,
        assessments: componentsForStudent,
        attendanceScore: scoreFor('attendance'),
        midtermScore: scoreFor('midterm'),
        finalExamScore: scoreFor('final'),
        assignmentScore: scoreFor('assignment'),
        classTestScore: scoreFor('ct'),
        presentationScore: scoreFor('presentation'),
        hasAllRequiredComponents: true,
        status: COMPONENT_STATUS.PUBLISHED,
        finalizedAt: { __serverTimestamp: true },
        publishedAt: { __serverTimestamp: true },
        updatedAt: { __serverTimestamp: true }
      }
    });
  }

  if (writes.length) {
    await commitDocs(env, writes);
  }

  return {
    finalized: writes.length > 0,
    results: writes.length,
    skipped
  };
}

export function assertCompleteCourseResults(courseResults, approvedEnrollments) {
  if (!approvedEnrollments.length) {
    throw httpError('No approved students are enrolled in this course.', 409);
  }

  if (!courseResults.length) {
    throw httpError('No results are available to publish.', 409);
  }

  const enrolledUids = new Set(
    approvedEnrollments.map(item => item.studentUid).filter(Boolean)
  );
  const resultUids = new Set(
    courseResults.map(item => item.studentUid).filter(Boolean)
  );

  if (
    enrolledUids.size !== approvedEnrollments.length ||
    resultUids.size !== courseResults.length ||
    enrolledUids.size !== resultUids.size ||
    [...enrolledUids].some(uid => !resultUids.has(uid))
  ) {
    throw httpError(
      'Results are incomplete or do not match the approved course roster. Re-submit grades before publishing.',
      409
    );
  }
}

async function handle(request, env) {
  const url = new URL(request.url);

  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204 });
  }

  if (
    url.pathname === '/health' &&
    request.method === 'GET'
  ) {
    return json({
      success: true,
      service: 'campus-connect-grade-api'
    });
  }

  const identity = await verifyFirebaseUser(
    request,
    env
  );

  const profile = await profileFor(
    env,
    identity.uid
  );

  profile.uid = identity.uid;

  const body = request.method === 'POST'
    ? await request.json().catch(() => ({}))
    : {};

  // GET GRADE SCALE
  if (
    url.pathname === '/api/admin/grade-scale' &&
    request.method === 'GET'
  ) {
    requireRole(profile, [
      'Teacher',
      'Program Coordinator',
      'Department Admin',
      'Super Admin'
    ]);

    return json({
      success: true,
      scale: await activeGradeScale(env)
    });
  }

  // UPDATE GRADE SCALE
  if (
    url.pathname === '/api/admin/grade-scale' &&
    request.method === 'POST'
  ) {
    requireRole(profile, ['Super Admin']);

    if (
      !Array.isArray(body.scale) ||
      body.scale.length !== 10
    ) {
      throw httpError('The grade scale must contain all 10 grade bands.', 400);
    }

    const scale = body.scale.map(item => ({
      min: Number(item.min),
      letter: validateText(
        item.letter,
        'Grade letter',
        4
      ).toUpperCase(),
      point: Number(item.point)
    })).sort((a, b) => b.min - a.min);

    const letters = new Set([
      'A+', 'A', 'A-', 'B+', 'B',
      'B-', 'C+', 'C', 'D', 'F'
    ]);

    if (
      scale.some(item =>
        !Number.isFinite(item.min) ||
        item.min < 0 ||
        item.min > 100 ||
        !Number.isFinite(item.point) ||
        item.point < 0 ||
        item.point > 4 ||
        !letters.has(item.letter)
      )
    ) {
      throw httpError('Invalid grade scale values.', 400);
    }

    if (
      scale[0].min !== 80 ||
      scale[scale.length - 1].min !== 0 ||
      new Set(scale.map(item => item.min)).size !== 10 ||
      new Set(scale.map(item => item.letter)).size !== 10
    ) {
      throw httpError('Grade thresholds and grade letters must be unique and include 80 and 0.', 400);
    }

    for (let index = 1; index < scale.length; index++) {
      if (
        scale[index - 1].point <
        scale[index].point
      ) {
        throw httpError('Grade points must not increase as grade thresholds decrease.', 400);
      }
    }

    await putDoc(
      env,
      'gradeSettings',
      'default',
      {
        scale,
        updatedBy: profile.uid,
        updatedAt: { __serverTimestamp: true }
      }
    );

    await writeAudit(
      env,
      profile,
      'UPDATE_GRADE_SCALE'
    );

    return json({
      success: true,
      scale
    });
  }

  // CREATE MANAGED ACCOUNT (Firebase Spark-compatible; no Cloud Functions)
  if (
    url.pathname === '/admin/create-user' &&
    request.method === 'POST'
  ) {
    requireRole(profile, ['Program Coordinator', 'Department Admin', 'Super Admin']);

    const name = validateText(body.name, 'Name', 100);
    const email = validateText(body.email, 'Email', 254).toLowerCase();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) {
      throw httpError('Enter a valid email address.', 400);
    }
    const password = String(body.password || '');
    const role = String(body.role || '').trim();
    const requestedDepartment = validateText(body.department, 'Department', 100);
    const department = DEPARTMENT_CANONICAL.get(requestedDepartment.toLowerCase());
    const studentId = String(body.studentId || '').trim();
    const semester = String(body.semester || '').trim();

    if (!department) {
      throw httpError('Select a valid BUBT department.', 400);
    }

    if (!['Teacher', 'Class Representative (CR)', 'Program Coordinator'].includes(role)) {
      throw httpError('This account role cannot be created from the admin screen.', 400);
    }
    if (password.length < 8 || password.length > 128) {
      throw httpError('Password must contain 8 to 128 characters.', 400);
    }
    if (
      isProgramCoordinatorRole(profile.role) &&
      (!['Teacher', 'Class Representative (CR)'].includes(role) ||
        !sameDepartment(profile.department, department))
    ) {
      throw httpError('Program Coordinators can create only Teacher and CR accounts in their own department.', 403);
    }
    if (role === 'Class Representative (CR)' && (!studentId || !ALLOWED_SEMESTERS.has(semester))) {
      throw httpError('A valid Student ID and semester (1stâ€“8th) are required for a CR account.', 400);
    }
    if (role !== 'Class Representative (CR)' && studentId) {
      throw httpError('Student ID is only valid for a CR account.', 400);
    }
    if (studentId) {
      const duplicate = await queryDocs(env, 'users', [eq('studentId', studentId)]);
      if (duplicate.length) {
        throw httpError('This Student ID is already in use.', 409);
      }
    }

    let createdAuth = null;
    try {
      const createResponse = await fetch(
        `https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${env.FIREBASE_API_KEY}`,
        {
          method: 'POST',
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({
            email,
            password,
            displayName: name,
            returnSecureToken: true
          })
        }
      );
      const createBody = await createResponse.json().catch(() => ({}));
      if (!createResponse.ok || !createBody.localId || !createBody.idToken) {
        const authMessage = createBody.error?.message === 'EMAIL_EXISTS'
          ? 'This email is already registered.'
          : 'Firebase Authentication could not create this account.';
        throw httpError(authMessage, createBody.error?.message === 'EMAIL_EXISTS' ? 409 : 400);
      }
      createdAuth = createBody;

      const uid = createBody.localId;
      const now = { __serverTimestamp: true };
      await commitDocs(env, [
        {
          collection: 'users',
          id: uid,
          data: {
            studentId: role === 'Class Representative (CR)' ? studentId : '',
            name,
            email,
            role,
            department,
            semester: role === 'Class Representative (CR)' ? semester : 'N/A',
            institution: 'BUBT',
            coursesCount: 0,
            notesCount: 0,
            eventsCount: 0,
            cgpa: 0,
            photoUrl: null,
            createdAt: now,
            createdBy: identity.uid
          }
        },
        {
          collection: 'auditLogs',
          id: crypto.randomUUID(),
          data: {
            action: 'CREATE_USER',
            targetUid: uid,
            targetRole: role,
            department,
            actorUid: identity.uid,
            actorRole: profile.role,
            createdAt: now
          }
        }
      ]);

      return json({
        success: true,
        uid,
        message: `${role} account created.`
      });
    } catch (error) {
      if (createdAuth?.idToken) {
        await fetch(
          `https://identitytoolkit.googleapis.com/v1/accounts:delete?key=${env.FIREBASE_API_KEY}`,
          {
            method: 'POST',
            headers: { 'content-type': 'application/json' },
            body: JSON.stringify({ idToken: createdAuth.idToken })
          }
        ).catch(() => {});
      }
      throw error;
    }
  }

  // TEACHER / ADMIN COURSE LIST
  if (
    url.pathname === '/api/teacher/courses' &&
    request.method === 'GET'
  ) {
    requireRole(profile, [
      'Teacher',
      'Program Coordinator',
      'Department Admin',
      'Super Admin'
    ]);

    let courses;

    if (profile.role === 'Teacher') {
      courses = await queryDocs(
        env,
        'courses',
        [eq('teacherUid', profile.uid)]
      );
    } else if (profile.role === 'Super Admin') {
      courses = await queryDocs(
        env,
        'courses'
      );
    } else {
      courses = await queryDocs(
        env,
        'courses',
        [
          departmentFilter(
            'department',
            profile.department
          )
        ]
      );
    }

    return json({
      success: true,
      courses
    });
  }

  // COURSE ROSTER
  const rosterMatch = url.pathname.match(
    /^\/api\/courses\/([^/]+)\/roster$/
  );

  if (
    rosterMatch &&
    request.method === 'GET'
  ) {
    const courseId = decodeURIComponent(
      rosterMatch[1]
    );

    const course = await assignedCourse(
      env,
      profile,
      courseId
    );

    const enrollments = await queryDocs(
      env,
      'courseEnrollments',
      [
        eq('courseId', courseId),
        eq('status', 'approved')
      ]
    );

    const students = [];

    for (const item of enrollments) {
      if (!item.studentUid) {
        continue;
      }

      if (
        item.department &&
        !sameDepartment(
          item.department,
          course.department
        )
      ) {
        continue;
      }

      if (
        item.semester &&
        String(item.semester) !==
          String(course.semester)
      ) {
        continue;
      }

      students.push({
        studentUid: item.studentUid,
        studentId: item.studentId || '',
        studentName: item.studentName || '',
        department: item.department || '',
        semester: item.semester ?? ''
      });
    }

    return json({
      success: true,
      students
    });
  }

  // CREATE ASSESSMENT
  if (
    url.pathname === '/api/assessments' &&
    request.method === 'POST'
  ) {
    requireRole(profile, ['Teacher']);
    const courseId = validateText(
      body.courseId,
      'Course ID',
      128
    );

    const course = await assignedCourse(
      env,
      profile,
      courseId
    );

    const lockedResults = await queryDocs(
      env,
      'results',
      [eq('courseId', courseId)]
    );

    if (
      lockedResults.some(item =>
        [
          'submitted',
          'under_review',
          'approved',
          'published'
        ].includes(item.status)
      )
    ) {
      throw httpError(
        'Assessment structure is locked after grade submission. Ask an administrator to return the results first.',
        409
      );
    }

    const title = validateText(
      body.title,
      'Assessment title',
      100
    );

    const type = validateText(
      body.type,
      'Assessment type',
      30
    ).toLowerCase();

    const maxMarks = Number(body.maxMarks);
    const weightage = Number(body.weightage);

    if (!ASSESSMENT_TYPES.has(type)) {
      throw httpError('Unsupported assessment type.', 400);
    }

    const isAssignmentAssessment = type === 'assignment';
    const maxMarksLimit = isAssignmentAssessment ? 10 : 1000;

    if (
      !Number.isFinite(maxMarks) ||
      maxMarks <= 0 ||
      maxMarks > maxMarksLimit
    ) {
      throw httpError(
        isAssignmentAssessment
          ? 'Assignment maximum marks must be between 1 and 10.'
          : 'Maximum marks must be between 1 and 1000.',
        400
      );
    }

    if (
      !Number.isFinite(weightage) ||
      weightage <= 0 ||
      weightage > 100
    ) {
      throw httpError('Weightage must be between 0 and 100.', 400);
    }

    const expectedWeight = fixedWeightFor({ type, title });

    if (expectedWeight === null) {
      throw httpError(
        'Unsupported assessment. Use Final, Midterm, Attendance, Assignment, CT, or Presentation.',
        400
      );
    }

    if (Math.abs(weightage - expectedWeight) > 0.01) {
      throw httpError(
        `${title} must use the fixed ${expectedWeight}% weight.`,
        400
      );
    }

    if (type === 'assignment') {
      throw httpError(
        'Assignment marks are managed from Assignment Management. Do not create a manual assignment assessment.',
        400
      );
    }

    const expectedComponentKey = componentKeyForAssessment({ type, title });
    const expectedMaxMarks =
      COMPONENT_DEFINITIONS[expectedComponentKey]?.maxMarks;

    if (
      expectedMaxMarks != null &&
      Math.abs(maxMarks - expectedMaxMarks) > 0.01
    ) {
      throw httpError(
        `${title} must use the canonical maximum of ${expectedMaxMarks} marks.`,
        400
      );
    }

    const existingAssessments = await queryDocs(
      env,
      'assessments',
      [eq('courseId', courseId)]
    );

    const normalizedTitle = normalizeAssessmentTitle(title);

    if (
      existingAssessments.some(
        item =>
          normalizeAssessmentTitle(item.title) ===
          normalizedTitle
      )
    ) {
      throw httpError(
        `An assessment named "${title}" already exists for this course.`,
        409
      );
    }

    if (
      body.dueDate &&
      Number.isNaN(
        Date.parse(String(body.dueDate))
      )
    ) {
      throw httpError('Invalid assessment due date.', 400);
    }

    const id = crypto.randomUUID();

    const assessment = {
      courseId,
      courseCode: course.code || '',
      courseTitle: course.title || '',
      department: course.department,
      semester: course.semester,
      teacherUid: profile.uid,
      title,
      type,
      maxMarks,
      weightage,
      description: String(
        body.description || ''
      ).trim().slice(0, 1000),
      dueDate: body.dueDate
        ? String(body.dueDate)
        : null,
      status: 'active',
      createdAt: { __serverTimestamp: true },
      updatedAt: { __serverTimestamp: true }
    };

    await putDoc(
      env,
      'assessments',
      id,
      assessment
    );

    await writeAudit(
      env,
      profile,
      'CREATE_ASSESSMENT',
      {
        assessmentId: id,
        courseId
      }
    );

    return json({
      success: true,
      assessment: {
        id,
        ...assessment
      }
    }, 201);
  }
    // ENSURE ONE COMBINED ASSIGNMENT ASSESSMENT PER COURSE
  if (
    url.pathname === '/api/assessments/combined-assignments' &&
    request.method === 'POST'
  ) {
    requireRole(profile, [
      'Teacher',
      'Program Coordinator',
      'Department Admin',
      'Super Admin'
    ]);

    const courseId = validateText(
      body.courseId,
      'Course ID',
      128
    );

    const course = await assignedCourse(
      env,
      profile,
      courseId
    );

    const digest = await crypto.subtle.digest(
      'SHA-256',
      new TextEncoder().encode(courseId)
    );

    const hash = Array.from(new Uint8Array(digest))
      .map(byte => byte.toString(16).padStart(2, '0'))
      .join('');

    const id = `combined_assignment_${hash}`;

    let existing = await getDoc(
      env,
      'assessments',
      id
    );

    // Backward-compat: if a course has an older/manual assignment assessment
    // record (different ID), reuse/normalize it instead of creating a duplicate.
    if (!existing) {
      const courseAssessments = await queryDocs(
        env,
        'assessments',
        [eq('courseId', courseId)]
      );
      const candidates = courseAssessments.filter(
        item => String(item.type || '').toLowerCase() === 'assignment'
      );
      if (candidates.length > 1) {
        throw httpError(
          'Multiple assignment assessment components exist for this course. Remove duplicates before continuing.',
          409
        );
      }
      if (candidates.length === 1) {
        existing = candidates[0];
      }
    }

    if (existing) {
  const expectedTeacherUid = course.teacherUid || profile.uid;

  const isValid =
    existing.courseId === courseId &&
    existing.assessmentKey === 'combined_assignments_v1' &&
    existing.type === 'assignment' &&
    Number(existing.maxMarks) === 100 &&
    existing.teacherUid === expectedTeacherUid &&
    existing.department === course.department &&
    existing.semester === course.semester &&
    existing.status === 'active';

  if (!isValid) {
    throw httpError(
      'Existing combined assignment assessment has invalid configuration.',
      409
    );
  }

  // Migrate the legacy 25% assignment component to the fixed 10% weight.
  if (Number(existing.weightage) !== 10) {
    await putDoc(
      env,
      'assessments',
      id,
      {
        ...existing,
        weightage: 10,
        updatedAt: { __serverTimestamp: true }
      }
    );
    existing.weightage = 10;
  }

  return json({
    success: true,
    created: false,
    assessment: existing
  });
}

    const lockedResults = await queryDocs(
      env,
      'results',
      [eq('courseId', courseId)]
    );

    if (
      lockedResults.some(item =>
        [
          'submitted',
          'under_review',
          'approved',
          'published'
        ].includes(item.status)
      )
    ) {
      throw httpError(
        'Course results are locked. Return results before creating this assessment.',
        409
      );
    }

    const assessment = {
      courseId,
      courseCode: course.code || '',
      courseTitle: course.title || '',
      department: course.department,
      semester: course.semester,
      teacherUid: course.teacherUid || profile.uid,
      title: 'Combined Assignments',
      type: 'assignment',
      maxMarks: 100,
      weightage: 10,
      description: 'Combined marks of all course assignments.',
      dueDate: null,
      assessmentKey: 'combined_assignments_v1',
      status: 'active',
      createdAt: { __serverTimestamp: true },
      updatedAt: { __serverTimestamp: true }
    };

    await putDoc(
      env,
      'assessments',
      id,
      assessment
    );

    return json({
      success: true,
      created: true,
      assessment: {
        id,
        ...assessment
      }
    }, 201);
  }

  // LIST COURSE ASSESSMENTS
  const assessmentsMatch = url.pathname.match(
    /^\/api\/courses\/([^/]+)\/assessments$/
  );

  if (
    assessmentsMatch &&
    request.method === 'GET'
  ) {
    const courseId = decodeURIComponent(
      assessmentsMatch[1]
    );

    await assignedCourse(
      env,
      profile,
      courseId
    );

    const assessments = await queryDocs(
      env,
      'assessments',
      [eq('courseId', courseId)]
    );

    return json({
      success: true,
      assessments
    });
  }

  // GET ASSESSMENT MARKS
  const marksMatch = url.pathname.match(
    /^\/api\/assessments\/([^/]+)\/marks$/
  );

  if (
    marksMatch &&
    request.method === 'GET'
  ) {
    const assessmentId = decodeURIComponent(
      marksMatch[1]
    );

    const assessment = await getDoc(
      env,
      'assessments',
      assessmentId
    );

    if (!assessment) {
      throw httpError(
        'Assessment not found.',
        404
      );
    }

    await assignedCourse(
      env,
      profile,
      assessment.courseId
    );

    const marks = await queryDocs(
      env,
      'assessmentMarks',
      [eq('assessmentId', assessmentId)]
    );

    return json({
      success: true,
      marks
    });
  }

  // SAVE STUDENT MARKS
  if (
    url.pathname === '/api/marks/save' &&
    request.method === 'POST'
  ) {
        requireRole(profile, ['Teacher']);

    const assessmentId = validateText(
      body.assessmentId,
      'Assessment ID',
      128
    );

    const assessment = await getDoc(
      env,
      'assessments',
      assessmentId
    );

    if (!assessment) {
      throw httpError(
        'Assessment not found.',
        404
      );
    }

    if (assessment.status !== 'active') {
      throw httpError(
        'Marks can only be saved for active assessments.',
        409
      );
    }

    const lockedComponent = await lockedComponentForAssessment(
      env,
      assessment
    );

    if (lockedComponent) {
      throw httpError(
        'This component has already been submitted. An administrator must request a revision before marks can be edited.',
        409
      );
    }

    const {
      maxMarks
    } = validateAssessment(assessment);

    if (
      String(assessment.type).toLowerCase() ===
      'attendance'
    ) {
      throw httpError(
        'Attendance marks are calculated automatically from class attendance records.',
        409
      );
    }

    if (String(assessment.type).toLowerCase() === 'assignment') {
      throw httpError(
        'Assignment marks must be managed through Assignment Management.',
        409
      );
    }

    const course = await assignedCourse(
      env,
      profile,
      assessment.courseId
    );

    if (
      !sameDepartment(
        course.department,
        assessment.department
      ) ||
      String(course.semester) !==
        String(assessment.semester)
    ) {
      throw httpError(
        'Assessment course information does not match.',
        409
      );
    }

    const studentUid = validateText(
      body.studentUid,
      'Student UID',
      128
    );

    const existingResult = await getDoc(
      env,
      'results',
      `${assessment.courseId}_${studentUid}`
    );

    if (
      existingResult &&
      existingResult.status !== 'draft'
    ) {
      throw httpError(
        'Marks are locked after submission. An administrator must return the result to Draft before editing.',
        409
      );
    }

    const enrollmentId =
      `${assessment.courseId}_${studentUid}`;

    const enrollment = await getDoc(
      env,
      'courseEnrollments',
      enrollmentId
    );

    if (
      !enrollment ||
      enrollment.status !== 'approved' ||
      enrollment.studentUid !== studentUid ||
      (
        enrollment.courseId &&
        enrollment.courseId !== assessment.courseId
      )
    ) {
      throw httpError(
        'Only officially approved students enrolled in this course can receive marks.',
        403
      );
    }

    const student = await profileFor(
      env,
      studentUid
    );

    if (
      !STUDENT_ROLES.has(student.role) ||
      !sameDepartment(
        student.department,
        assessment.department
      ) ||
      String(student.semester) !==
        String(assessment.semester)
    ) {
      throw httpError(
        'Student does not belong to this course cohort.',
        403
      );
    }

    if (
      enrollment.department &&
      !sameDepartment(
        enrollment.department,
        assessment.department
      )
    ) {
      throw httpError(
        'Enrollment department does not match the assessment.',
        403
      );
    }

    if (
      enrollment.semester !== undefined &&
      enrollment.semester !== null &&
      String(enrollment.semester) !==
        String(assessment.semester)
    ) {
      throw httpError(
        'Enrollment semester does not match the assessment.',
        403
      );
    }

    const status = String(
      body.markStatus || 'present'
    ).toLowerCase();

    if (
      ![
        'present',
        'absent',
        'incomplete'
      ].includes(status)
    ) {
      throw httpError('Invalid mark status.', 400);
    }

    const marks = status === 'present'
      ? Number(body.marks)
      : null;

    if (
      status === 'present' &&
      (
        !Number.isFinite(marks) ||
        marks < 0 ||
        marks > maxMarks
      )
    ) {
      throw httpError(`Marks must be between 0 and ${maxMarks}.`, 400);
    }

    const id =
      `${assessmentId}_${studentUid}`;

    const record = {
      assessmentId,
      courseId: assessment.courseId,
      studentUid,
      studentId:
        student.studentId ||
        enrollment.studentId ||
        '',
      studentName:
        student.name ||
        enrollment.studentName ||
        '',
      department: assessment.department,
      semester: assessment.semester,
      teacherUid: assessment.teacherUid,
      marks,
      maxMarks,
      markStatus: status,
      remarks: String(
        body.remarks || ''
      ).trim().slice(0, 500),
      updatedBy: profile.uid,
      updatedAt: { __serverTimestamp: true }
    };

    await putDoc(
      env,
      'assessmentMarks',
      id,
      record
    );

    await writeAudit(
      env,
      profile,
      'SAVE_ASSESSMENT_MARKS',
      {
        assessmentId,
        courseId: assessment.courseId,
        studentUid
      }
    );

    return json({
      success: true,
      mark: {
        id,
        ...record
      }
    });
  }

  // LIST missing-submission resolutions for an assignment (teacher/admin)
  if (
    url.pathname === '/api/assignments/missing-resolutions' &&
    request.method === 'GET'
  ) {
    requireRole(profile, ['Teacher', 'Program Coordinator', 'Department Admin', 'Super Admin']);
    const assignmentId = validateText(url.searchParams.get('assignmentId'), 'Assignment ID', 128);
    const assignment = await getDoc(env, 'assignments', assignmentId);
    if (!assignment) throw httpError('Assignment not found.', 404);
    await assignedCourse(env, profile, assignment.courseId);
    const resolutions = await queryDocs(env, 'assignmentMissingResolutions', [eq('assignmentId', assignmentId)]);
    return json({ success: true, resolutions });
  }

  // RESOLVE A MISSING ASSIGNMENT SUBMISSION (explicit teacher decision, no auto-zero)
  if (
    url.pathname === '/api/assignments/resolve-missing' &&
    request.method === 'POST'
  ) {
    requireRole(profile, ['Teacher']);

    const assignmentId = validateText(body.assignmentId, 'Assignment ID', 128);
    const studentUid = validateText(body.studentUid, 'Student UID', 128);
    const reason = validateText(body.reason, 'Reason', 500);
    const confirm = body.confirm === true;
    const decision = String(body.decision || 'not_submitted_zero').trim();

    if (decision !== 'not_submitted_zero') {
      throw httpError('Unsupported missing-submission decision.', 400);
    }
    if (!confirm) {
      throw httpError('Explicit confirmation is required before marking a missing submission as 0.', 400);
    }
    if (!reason) {
      throw httpError('A reason is required for an explicit missing-submission decision.', 400);
    }

    const assignment = await getDoc(env, 'assignments', assignmentId);
    if (!assignment) {
      throw httpError('Assignment not found.', 404);
    }

    const course = await assignedCourse(env, profile, assignment.courseId);
    if (String(assignment.department || '') && !sameDepartment(assignment.department, course.department)) {
      throw httpError('Assignment does not belong to this course cohort.', 409);
    }

    // Prevent resolution before the deadline.
    const dueMs = Date.parse(assignment.dueAt || '');
    if (!Number.isFinite(dueMs)) {
      throw httpError('Assignment deadline is invalid; cannot resolve missing submission.', 409);
    }
    if (Date.now() < dueMs) {
      throw httpError('Missing submission can only be resolved after the assignment deadline has passed.', 409);
    }

    // The resolution record is an auditable decision ledger only. It does NOT
    // mutate published/locked marks by itself. If the Assignment component is
    // already submitted/locked, we still record the decision but the grade
    // effect is applied only after an admin requests revision and the teacher
    // re-syncs + re-submits the component (existing revision/approval flow).
    const lockedComponent = await getDoc(env, 'gradeComponents', componentDocId(assignment.courseId, 'assignment'));
    const componentLocked = !!(lockedComponent && LOCKED_COMPONENT_STATUSES.has(lockedComponent.status));

    const enrollmentId = `${assignment.courseId}_${studentUid}`;
    const enrollment = await getDoc(env, 'courseEnrollments', enrollmentId);
    if (
      !enrollment ||
      enrollment.status !== 'approved' ||
      enrollment.studentUid !== studentUid ||
      (enrollment.courseId && enrollment.courseId !== assignment.courseId)
    ) {
      throw httpError('Only officially approved students enrolled in this course can be marked as not submitted.', 403);
    }

    const student = await profileFor(env, studentUid);
    if (
      !STUDENT_ROLES.has(student.role) ||
      !sameDepartment(student.department, course.department) ||
      String(student.semester) !== String(course.semester)
    ) {
      throw httpError('Student does not belong to this course cohort.', 403);
    }

    // Must be truly missing (no submission record for this student+assignment).
    const submissions = await queryDocs(env, 'submissions', [eq('assignmentId', assignmentId)]);
    const existing = submissions.find((s) => String(s.userId || s.studentUid || '').trim() === studentUid);
    if (existing) {
      throw httpError('A submission exists for this student. Grade the submission instead of marking it as not submitted.', 409);
    }

    const resolutionId = `${assignmentId}_${studentUid}`;
    const previous = await getDoc(env, 'assignmentMissingResolutions', resolutionId);

    const record = {
      assignmentId,
      courseId: assignment.courseId,
      studentUid,
      studentId: student.studentId || enrollment.studentId || '',
      studentName: student.name || enrollment.studentName || '',
      department: course.department,
      semester: course.semester,
      decision,
      marks: 0,
      reason,
      status: 'resolved',
      resolvedBy: profile.uid,
      resolvedByName: profile.name || profile.displayName || '',
      resolvedByRole: profile.role,
      resolvedAt: { __serverTimestamp: true },
      deadlineAt: assignment.dueAt,
      updatedBy: profile.uid,
      updatedAt: { __serverTimestamp: true },
      ...(previous ? { correctedFrom: { decision: previous.decision || null, reason: previous.reason || null, resolvedBy: previous.resolvedBy || null, resolvedAt: previous.resolvedAt || null } } : {})
    };

    await putDoc(env, 'assignmentMissingResolutions', resolutionId, record);
    await writeAudit(env, profile, previous ? 'CORRECT_MISSING_ASSIGNMENT_RESOLUTION' : 'RESOLVE_MISSING_ASSIGNMENT', {
      assignmentId,
      courseId: assignment.courseId,
      studentUid,
      decision,
      reason,
      previousDecision: previous?.decision || null,
    });

    return json({
      success: true,
      resolution: { id: resolutionId, ...record },
      componentLocked,
      requiresRevisionResync: componentLocked,
      message: componentLocked
        ? 'Missing-submission decision saved. The Assignment component is locked, so marks will change only after an admin requests revision and you re-sync and re-submit the component.'
        : 'Missing-submission decision saved. Re-sync assignment marks before submitting the Assignment component.'
    });
  }

  // SYNC ALL COURSE ASSIGNMENTS INTO ONE COMBINED ASSESSMENT
  if (
    url.pathname === '/api/assignments/sync-combined-marks' &&
    request.method === 'POST'
  ) {
    requireRole(profile, [
      'Teacher',
      'Program Coordinator',
      'Department Admin',
      'Super Admin'
    ]);

    const courseId = validateText(
      body.courseId,
      'Course ID',
      128
    );

    const course = await assignedCourse(env, profile, courseId);

    const combinedAssessments = await queryDocs(
      env,
      'assessments',
      [
        eq('courseId', courseId),
        eq('assessmentKey', 'combined_assignments_v1')
      ]
    );

    if (combinedAssessments.length !== 1) {
      throw httpError(
        'Combined assignment assessment is missing or duplicated.',
        409
      );
    }

    const assessment = combinedAssessments[0];

    if (
      assessment.status !== 'active' ||
      assessment.type !== 'assignment' ||
      Number(assessment.maxMarks) !== 100 ||
      Number(assessment.weightage) !== 10 ||
      !sameDepartment(assessment.department, course.department) ||
      String(assessment.semester) !== String(course.semester)
    ) {
      throw httpError(
        'Combined assignment assessment configuration is invalid.',
        409
      );
    }

    const lockedComponent = await getDoc(
      env,
      'gradeComponents',
      componentDocId(courseId, 'assignment')
    );

    if (
      lockedComponent &&
      LOCKED_COMPONENT_STATUSES.has(lockedComponent.status)
    ) {
      throw httpError(
        'The Assignment component has already been submitted. An administrator must request a revision before marks can be updated.',
        409
      );
    }

    const assignments = await queryDocs(
      env,
      'assignments',
      [eq('courseId', courseId)]
    );

    if (assignments.length > 2) {
      throw httpError(
        'A course may have at most 2 assignments (Assignment 1 and Assignment 2). Remove duplicates before syncing.',
        409
      );
    }

    // Universal policy: each assignment is marked out of at most 10;
    // the combined raw maximum for two assignments is 20. Invalid existing
    // records are rejected, never silently rescaled or rewritten.
    for (const a of assignments) {
      const m = Number(a.maxMarks);
      if (!Number.isFinite(m) || m <= 0 || m > 10) {
        throw httpError(
          `Invalid assignment max marks for "${a.title || a.id}". Each assignment maximum must be between 1 and 10.`,
          409
        );
      }
    }

    const enrollments = await queryDocs(
      env,
      'courseEnrollments',
      [
        eq('courseId', courseId),
        eq('status', 'approved')
      ]
    );

    if (!enrollments.length) {
      throw httpError('No approved students found for this course.', 409);
    }

    const submissionsByAssignment = new Map();
    const missingResolutionsByAssignment = new Map();

    for (const assignment of assignments) {
      if (assignment.courseId !== courseId) {
        throw httpError(
          `Invalid assignment configuration: ${assignment.title || assignment.id}.`,
          409
        );
      }

      if (
        assignment.gradeAssessmentId &&
        assignment.gradeAssessmentId !== assessment.id
      ) {
        throw httpError(
          'An assignment references a different combined assessment.',
          409
        );
      }

      submissionsByAssignment.set(
        assignment.id,
        await queryDocs(
          env,
          'submissions',
          [eq('assignmentId', assignment.id)]
        )
      );

      missingResolutionsByAssignment.set(
        assignment.id,
        await queryDocs(
          env,
          'assignmentMissingResolutions',
          [eq('assignmentId', assignment.id)]
        )
      );
    }

    const writes = [];
    const now = Date.now();

    for (const enrollment of enrollments) {
      const studentUid = enrollment.studentUid;

      if (!studentUid || enrollment.courseId !== courseId) {
        throw httpError(
          'An approved enrollment has an invalid student identity.',
          409
        );
      }

      const student = await profileFor(env, studentUid);

      if (
        !STUDENT_ROLES.has(student.role) ||
        !sameDepartment(student.department, course.department) ||
        String(student.semester) !== String(course.semester)
      ) {
        throw httpError(
          `Student ${enrollment.studentId || studentUid} does not match this course.`,
          409
        );
      }

      const aggregate = aggregateAssignmentMarks({
        assignments,
        submissionsByAssignment,
        missingResolutionsByAssignment,
        studentUid,
        now
      });

      const percentage = aggregate.percentage;

      const markId = `${assessment.id}_${studentUid}`;

      writes.push({
        collection: 'assessmentMarks',
        id: markId,
        data: {
          assessmentId: assessment.id,
          courseId,
          studentUid,
          studentId: student.studentId || enrollment.studentId || '',
          studentName: student.name || enrollment.studentName || '',
          department: course.department,
          semester: course.semester,
          teacherUid: assessment.teacherUid,
          marks: percentage,
          maxMarks: 100,
          markStatus: aggregate.incomplete ? 'incomplete' : 'present',
          remarks: aggregate.incomplete
            ? `Incomplete: ${(aggregate.incompleteReasons || []).join('; ').slice(0, 900)}`
            : 'Automatically calculated from all course assignments.',
          updatedBy: profile.uid,
          updatedAt: { __serverTimestamp: true }
        }
      });
    }

    for (const write of writes) {
      await putDoc(env, write.collection, write.id, write.data);
    }

    await writeAudit(
      env,
      profile,
      'SYNC_COMBINED_ASSIGNMENT_MARKS',
      {
        courseId,
        assessmentId: assessment.id,
        studentCount: writes.length,
        assignmentCount: assignments.length
      }
    );

    return json({
      success: true,
      synced: writes.length,
      assignmentCount: assignments.length,
      assessmentId: assessment.id
    });
  }

  // REPAIR ATTENDANCE ASSESSMENT METADATA (admin-only, no mark changes).
  // Source of truth: course document. Repairs only metadata fields that differ.
  if (
    url.pathname === '/api/assessments/attendance/repair-metadata' &&
    request.method === 'POST'
  ) {
    requireRole(profile, ADMIN_ROLES);

    const courseId = validateText(body.courseId, 'Course ID', 128);
    const course = await assignedCourse(env, profile, courseId, true);

    if (profile.role !== 'Super Admin' && !sameDepartment(profile.department, course.department)) {
      throw httpError('You can repair attendance metadata only for courses in your own department.', 403);
    }

    const courseAssessments = await queryDocs(env, 'assessments', [
      eq('courseId', courseId)
    ]);
    const attendanceAssessments = courseAssessments.filter(
      item => String(item.type || '').toLowerCase() === 'attendance'
    );

    // Safety: never guess when duplicates/ambiguity exists.
    if (attendanceAssessments.length === 0) {
      throw httpError('No Attendance assessment found for this course.', 404);
    }
    if (attendanceAssessments.length > 1) {
      throw httpError(
        'Multiple Attendance assessments exist for this course. Resolve duplicates before repairing metadata.',
        409
      );
    }

    const assessment = attendanceAssessments[0];
    const plan = getAttendanceMetadataRepairPlan({ course, assessment });
    if (!plan.ok) {
      throw httpError(
        `Attendance assessment cannot be metadata-repaired automatically. Found: ${plan.issues.join(', ')}. Only active canonical 5-mark/5% attendance assessments with matching courseId can be repaired.`,
        409
      );
    }

    const expected = plan.expected;
    const changedFields = plan.changedFields;
    const current = plan.current;

    if (!changedFields.length) {
      return json({
        success: true,
        repaired: false,
        needsRepair: false,
        assessmentId: assessment.id,
        courseId,
        changedFields: [],
        current,
        expected,
        message: 'Attendance assessment metadata already matches the course.',
      });
    }

    if (body.confirm !== true) {
      return json({
        success: true,
        repaired: false,
        needsRepair: true,
        assessmentId: assessment.id,
        courseId,
        changedFields,
        current,
        expected,
        message: 'Attendance assessment metadata mismatch detected. Confirm repair to apply.',
      });
    }

    const meta = await getDocWithMeta(env, 'assessments', assessment.id);
    if (!meta?.data) {
      throw httpError('Attendance assessment was not found during repair.', 404);
    }
    const latest = meta.data;
    // Re-validate latest state to prevent stale/concurrent unsafe repair.
    const latestIssues = [];
    if (latest.courseId !== courseId) latestIssues.push('courseId mismatch');
    if (String(latest.type || '').toLowerCase() !== 'attendance') latestIssues.push('type mismatch');
    if (latest.status !== 'active') latestIssues.push(`status=${String(latest.status ?? 'missing')}`);
    if (Number(latest.maxMarks) !== FIXED_WEIGHTS.attendance) latestIssues.push(`maxMarks=${String(latest.maxMarks ?? 'missing')}`);
    if (Number(latest.weightage) !== FIXED_WEIGHTS.attendance) latestIssues.push(`weightage=${String(latest.weightage ?? 'missing')}`);
    if (latestIssues.length) {
      throw httpError(
        `Attendance assessment cannot be metadata-repaired automatically. Found: ${latestIssues.join(', ')}.`,
        409
      );
    }

    const latestPlan = getAttendanceMetadataRepairPlan({ course, assessment: latest });
    if (!latestPlan.ok) {
      throw httpError(
        `Attendance assessment cannot be metadata-repaired automatically. Found: ${latestPlan.issues.join(', ')}.`,
        409
      );
    }
    const latestPatch = latestPlan.patch;
    const latestChangedFields = latestPlan.changedFields;
    if (!latestChangedFields.length) {
      return json({
        success: true,
        repaired: false,
        needsRepair: false,
        assessmentId: assessment.id,
        courseId,
        changedFields: [],
        message: 'Attendance assessment metadata already matches the course.',
      });
    }

    const now = new Date().toISOString();
    await putDocWithPrecondition(env, 'assessments', assessment.id, {
      ...latestPatch,
      updatedAt: now,
      metadataRepairedAt: now,
      metadataRepairedBy: profile.uid,
    }, meta.updateTime);

    await writeAudit(env, profile, 'REPAIR_ATTENDANCE_ASSESSMENT_METADATA', {
      courseId,
      assessmentId: assessment.id,
      changedFields: latestChangedFields,
      before: Object.fromEntries(latestChangedFields.map((f) => [f, latest[f] ?? ''])),
      after: Object.fromEntries(latestChangedFields.map((f) => [f, latestPatch[f] ?? ''])),
    });

    return json({
      success: true,
      repaired: true,
      needsRepair: false,
      assessmentId: assessment.id,
      courseId,
      changedFields: latestChangedFields,
      before: Object.fromEntries(latestChangedFields.map((f) => [f, latest[f] ?? ''])),
      after: Object.fromEntries(latestChangedFields.map((f) => [f, latestPatch[f] ?? ''])),
      message: 'Attendance assessment metadata repaired.',
    });
  }

  // SYNC ATTENDANCE MARKS independently of whole-course grade submission.
  // Called immediately after attendance is saved. Authorization matches
  // attendance management: Teacher (assigned course), Program Coordinator
  // (same department, CSE/BSc in CSE compatible), Super Admin (all courses).
  if (
    url.pathname === '/api/attendance/sync' &&
    request.method === 'POST'
  ) {
    requireRole(profile, ATTENDANCE_SYNC_ROLES);

    const courseId = validateText(body.courseId, 'Course ID', 128);
    // assignedCourse enforces teacher ownership and admin department scope.
    const course = await assignedCourse(env, profile, courseId, true);

    if (profile.role === 'Teacher' && course.teacherUid !== profile.uid) {
      throw httpError(
        'This course is not assigned to your account.',
        403
      );
    }

    const lockedAttendance = await getDoc(
      env,
      'gradeComponents',
      componentDocId(courseId, 'attendance')
    );

    if (
      lockedAttendance &&
      LOCKED_COMPONENT_STATUSES.has(lockedAttendance.status)
    ) {
      throw httpError(
        'The Attendance component has already been submitted. An administrator must request a revision before attendance marks can be recalculated.',
        409
      );
    }

    const enrollments = await queryDocs(env, 'courseEnrollments', [
      eq('courseId', courseId),
      eq('status', 'approved')
    ]);

    if (!enrollments.length) {
      throw httpError('No approved students found for this course.', 409);
    }

    if (enrollments.some(item => !item.studentUid)) {
      throw httpError('An approved enrollment has no student UID.', 409);
    }

    const courseAssessments = await queryDocs(env, 'assessments', [
      eq('courseId', courseId)
    ]);
    const attendanceAssessments = courseAssessments.filter(
      item => String(item.type || '').toLowerCase() === 'attendance'
    );
    const activeAttendanceAssessments = attendanceAssessments.filter(
      item => item.status === 'active'
    );
    const attendanceCandidates =
      activeAttendanceAssessments.length > 0
        ? activeAttendanceAssessments
        : attendanceAssessments;

    if (attendanceCandidates.length > 1) {
      throw httpError('Multiple attendance assessments exist for this course. Resolve duplicates before syncing.', 409);
    }

    let assessment = attendanceCandidates[0];
    if (!assessment) {
      const assessmentId = await stableDocumentId('attendance', courseId);
      assessment = {
        id: assessmentId,
        courseId,
        courseCode: course.code || '',
        courseTitle: course.title || course.name || '',
        department: course.department,
        semester: course.semester,
        teacherUid: profile.uid,
        title: 'Attendance',
        type: 'attendance',
        maxMarks: FIXED_WEIGHTS.attendance,
        weightage: FIXED_WEIGHTS.attendance,
        description: 'Automatically calculated from class attendance records.',
        assessmentKey: 'attendance_v1',
        status: 'active',
        createdAt: { __serverTimestamp: true },
        updatedAt: { __serverTimestamp: true }
      };
      await putDoc(env, 'assessments', assessmentId, assessment);
    }

    const attendanceConfigIssues = [];
    if (assessment.status !== 'active') {
      attendanceConfigIssues.push(`status=${String(assessment.status ?? 'missing')}`);
    }
    if (Number(assessment.maxMarks) !== FIXED_WEIGHTS.attendance) {
      attendanceConfigIssues.push(`maxMarks=${String(assessment.maxMarks ?? 'missing')}`);
    }
    if (Number(assessment.weightage) !== FIXED_WEIGHTS.attendance) {
      attendanceConfigIssues.push(`weightage=${String(assessment.weightage ?? 'missing')}`);
    }
    if (!sameDepartment(assessment.department, course.department)) {
      attendanceConfigIssues.push('department mismatch');
    }
    if (String(assessment.semester) !== String(course.semester)) {
      attendanceConfigIssues.push('semester mismatch');
    }
    if (attendanceConfigIssues.length) {
      throw httpError(
        `Attendance assessment must be active and use the fixed 5-mark / 5% configuration for this course. Found: ${attendanceConfigIssues.join(', ')}. Expected: status=active, maxMarks=5, weightage=5, department=${course.department}, semester=${course.semester}.`,
        409
      );
    }

    const attendanceRecords = await queryDocs(env, 'attendance', [
      eq('courseId', courseId)
    ]);
    const summary = attendanceSummary(attendanceRecords);
    const heldSessions = summary.heldSessions.size;

    const writes = [];
    for (const enrollment of enrollments) {
      const studentUid = enrollment.studentUid;
      const attendedSessions =
        summary.attendedByUid.get(studentUid)?.size || 0;
      const attendancePercent = heldSessions > 0
        ? (attendedSessions * 100) / heldSessions
        : 0;
      const calculated = attendanceMarkForPercent(
        attendancePercent,
        heldSessions
      );

      writes.push({
        collection: 'assessmentMarks',
        id: `${assessment.id}_${studentUid}`,
        data: {
          assessmentId: assessment.id,
          courseId,
          studentUid,
          studentId: enrollment.studentId || '',
          studentName: enrollment.studentName || enrollment.name || '',
          department: course.department,
          semester: course.semester,
          teacherUid: assessment.teacherUid || course.teacherUid || profile.uid,
          marks: calculated.score,
          maxMarks: FIXED_WEIGHTS.attendance,
          markStatus: calculated.markStatus,
          attendancePercent: Math.round(attendancePercent * 100) / 100,
          attendanceClasses: heldSessions,
          remarks: heldSessions > 0
            ? 'Automatically calculated from distinct held class sessions. Late counts as present.'
            : 'Attendance not finalized: no held class sessions found.',
          updatedBy: profile.uid,
          updatedAt: { __serverTimestamp: true }
        }
      });
    }

    for (const write of writes) {
      await putDoc(env, write.collection, write.id, write.data);
    }

    await writeAudit(env, profile, 'SYNC_ATTENDANCE_MARKS', {
      courseId,
      assessmentId: assessment.id,
      studentCount: writes.length,
      attendanceRecordCount: attendanceRecords.length
    });

    return json({
      success: true,
      synced: writes.length,
      attendanceRecordCount: attendanceRecords.length,
      assessmentId: assessment.id
    });
  }

  // =====================================================
  // COMPONENT-WISE GRADE WORKFLOW
  // =====================================================

  // LIST COURSE COMPONENTS AND THEIR LIFECYCLE STATE
  const componentsMatch = url.pathname.match(
    /^\/api\/courses\/([^/]+)\/components$/
  );

  if (componentsMatch && request.method === 'GET') {
    const courseId = decodeURIComponent(componentsMatch[1]);
    const course = await assignedCourse(env, profile, courseId);

    const [assessments, records] = await Promise.all([
      queryDocs(env, 'assessments', [eq('courseId', courseId)]),
      queryDocs(env, 'gradeComponents', [eq('courseId', courseId)])
    ]);

    const recordByKey = new Map(
      records.map(record => [record.componentKey, record])
    );

    const components = COMPONENT_ORDER.map(componentKey => {
      const definition = COMPONENT_DEFINITIONS[componentKey];
      const matching = assessments.filter(
        assessment =>
          assessment.status === 'active' &&
          componentKeyForAssessment(assessment) === componentKey
      );
      const assessment =
        componentKey === 'assignment'
          ? matching.find(
              item => item.assessmentKey === 'combined_assignments_v1'
            ) || matching[0] || null
          : matching[0] || null;

      const record = recordByKey.get(componentKey) || null;

      return {
        componentKey,
        title: definition.title,
        maxMarks: definition.maxMarks,
        weightage: definition.weightage,
        status: record?.status || COMPONENT_STATUS.DRAFT,
        studentCount: Number(record?.studentCount || 0),
        version: Number(record?.version || 0),
        submittedAt: record?.submittedAt || null,
        reviewedAt: record?.reviewedAt || null,
        publishedAt: record?.publishedAt || null,
        reviewNote: record?.reviewNote || '',
        assessment: assessment
          ? {
              id: assessment.id,
              title: assessment.title,
              type: assessment.type,
              maxMarks: Number(assessment.maxMarks),
              weightage: Number(assessment.weightage)
            }
          : null,
        record
      };
    });

    return json({
      success: true,
      courseId,
      course: {
        code: course.code || '',
        title: course.title || '',
        department: course.department,
        semester: course.semester,
        teacherUid: course.teacherUid || ''
      },
      components
    });
  }

  // SUBMIT ONE COMPONENT FOR ALL APPROVED STUDENTS
  const componentSubmitMatch = url.pathname.match(
    /^\/api\/components\/([^/]+)\/([^/]+)\/submit$/
  );

  if (componentSubmitMatch && request.method === 'POST') {
    requireRole(profile, COMPONENT_SUBMIT_ROLES);

    const courseId = decodeURIComponent(componentSubmitMatch[1]);
    const componentKey = componentKeyOrThrow(
      decodeURIComponent(componentSubmitMatch[2])
    );
    const definition = componentDefinitionFor(componentKey);
    const course = await assignedCourse(env, profile, courseId);

    const existing = await getDoc(
      env,
      'gradeComponents',
      componentDocId(courseId, componentKey)
    );

    if (existing && LOCKED_COMPONENT_STATUSES.has(existing.status)) {
      throw httpError(
        `${definition.title} has already been submitted (${existing.status.replace(/_/g, ' ')}).`,
        409
      );
    }

    const assessment = await componentAssessmentsFor(
      env,
      courseId,
      componentKey
    );

    if (!assessment) {
      throw httpError(
        `${definition.title} is not configured for this course yet. Sync the ${definition.title.toLowerCase()} marks first.`,
        409
      );
    }

    const enrollmentList = await queryDocs(
      env,
      'courseEnrollments',
      [eq('courseId', courseId), eq('status', 'approved')]
    );

    if (!enrollmentList.length) {
      throw httpError('No approved students are enrolled in this course.', 409);
    }

    let attendance = null;
    let marksByStudent = new Map();

    if (componentKey === 'attendance') {
      const attendanceRecords = await queryDocs(env, 'attendance', [
        eq('courseId', courseId)
      ]);
      attendance = attendanceSummary(attendanceRecords);
    } else {
      const marks = await queryDocs(env, 'assessmentMarks', [
        eq('assessmentId', assessment.id)
      ]);
      marksByStudent = new Map(
        marks.map(mark => [mark.studentUid, mark])
      );
    }

    const assessmentMaxMarks = Number(assessment.maxMarks);

    if (!Number.isFinite(assessmentMaxMarks) || assessmentMaxMarks <= 0) {
      throw httpError('Assessment maximum marks are invalid.', 409);
    }

    const students = [];

    for (const enrollment of enrollmentList) {
      const studentUid = enrollment.studentUid;

      if (!studentUid) {
        throw httpError('An approved enrollment has no student UID.', 409);
      }

      const student = await profileFor(env, studentUid);

      if (
        !STUDENT_ROLES.has(student.role) ||
        !sameDepartment(student.department, course.department) ||
        String(student.semester) !== String(course.semester)
      ) {
        throw httpError(
          `Student ${enrollment.studentId || studentUid} does not match this course.`,
          409
        );
      }

      const identity = {
        studentUid,
        studentId: student.studentId || enrollment.studentId || '',
        studentName:
          student.name || enrollment.studentName || enrollment.name || ''
      };

      if (componentKey === 'attendance') {
        const heldSessions = attendance.heldSessions.size;
        const attendedSessions =
          attendance.attendedByUid.get(studentUid)?.size || 0;
        const percent = heldSessions > 0
          ? (attendedSessions * 100) / heldSessions
          : 0;
        const calculated = attendanceMarkForPercent(percent, heldSessions);

        if (calculated.markStatus !== 'present') {
          throw httpError(
            `Attendance cannot be submitted because no held class sessions are recorded for ${identity.studentName || identity.studentId}.`,
            409
          );
        }

        students.push({
          ...identity,
          marks: calculated.score,
          maxMarks: definition.maxMarks,
          markStatus: 'present',
          attendancePercent: Math.round(percent * 100) / 100,
          attendanceClasses: heldSessions
        });
        continue;
      }

      const mark = marksByStudent.get(studentUid);
      const markStatus = String(
        mark?.markStatus ||
          (mark?.marks != null ? 'present' : 'incomplete')
      ).toLowerCase();

      if (
        !mark ||
        markStatus === 'incomplete' ||
        !['present', 'absent'].includes(markStatus)
      ) {
        const reason = !mark
          ? 'no synced mark record found'
          : markStatus === 'incomplete'
            ? (String(mark.remarks || '').trim() || 'mark is marked incomplete (a due assignment may be ungraded/missing, or an assignment is not yet due)')
            : `invalid mark status \"${markStatus}\"`;
        throw httpError(
          `Marks are incomplete for ${identity.studentName || identity.studentId} (${definition.title}): ${reason}. Sync marks after grading all due assignments.`,
          409
        );
      }

      if (
        mark.assessmentId !== assessment.id ||
        mark.studentUid !== studentUid ||
        mark.courseId !== courseId
      ) {
        throw httpError(
          'An assessment mark references an invalid student or course.',
          409
        );
      }

      const rawMarks =
        markStatus === 'absent' ? 0 : Number(mark.marks);

      if (
        !Number.isFinite(rawMarks) ||
        rawMarks < 0 ||
        rawMarks > assessmentMaxMarks
      ) {
        throw httpError(
          `Invalid marks found for ${identity.studentName || identity.studentId}.`,
          409
        );
      }

      students.push({
        ...identity,
        marks: normalizedComponentMark(
          rawMarks,
          assessmentMaxMarks,
          definition.maxMarks
        ),
        maxMarks: definition.maxMarks,
        markStatus
      });
    }

    const version = Number(existing?.version || 0) + 1;

    const record = {
      courseId,
      courseCode: course.code || '',
      courseTitle: course.title || '',
      department: course.department,
      semester: course.semester,
      teacherUid: course.teacherUid || profile.uid,
      componentKey,
      title: definition.title,
      maxMarks: definition.maxMarks,
      weightage: definition.weightage,
      assessmentId: assessment.id,
      status: COMPONENT_STATUS.PENDING_REVIEW,
      students,
      studentCount: students.length,
      version,
      submittedBy: profile.uid,
      submittedAt: { __serverTimestamp: true },
      reviewedBy: null,
      reviewedAt: null,
      reviewNote: '',
      publishedBy: null,
      publishedAt: null,
      updatedBy: profile.uid,
      updatedAt: { __serverTimestamp: true }
    };

    await putDoc(
      env,
      'gradeComponents',
      componentDocId(courseId, componentKey),
      record
    );

    await writeAudit(env, profile, 'SUBMIT_GRADE_COMPONENT', {
      courseId,
      componentKey,
      studentCount: students.length,
      version
    });

    return json({
      success: true,
      component: {
        id: componentDocId(courseId, componentKey),
        ...record
      }
    });
  }

  // ADMIN PENDING COMPONENT QUEUE
  if (
    url.pathname === '/api/admin/pending-components' &&
    request.method === 'GET'
  ) {
    requireRole(profile, ADMIN_ROLES);

    const allComponents = await queryDocs(env, 'gradeComponents');
    const requestedStatus = String(
      url.searchParams.get('status') || ''
    ).trim();

    const visible = allComponents.filter(component => {
      if (
        profile.role !== 'Super Admin' &&
        !sameDepartment(profile.department, component.department)
      ) {
        return false;
      }

      if (requestedStatus) return component.status === requestedStatus;

      return [
        COMPONENT_STATUS.PENDING_REVIEW,
        COMPONENT_STATUS.APPROVED,
        COMPONENT_STATUS.REVISION_REQUIRED
      ].includes(component.status);
    });

    visible.sort((a, b) =>
      String(b.submittedAt || '').localeCompare(String(a.submittedAt || ''))
    );

    return json({
      success: true,
      components: visible
    });
  }

  // REVIEW A SUBMITTED COMPONENT
  const componentReviewMatch = url.pathname.match(
    /^\/api\/components\/([^/]+)\/([^/]+)\/review$/
  );

  if (componentReviewMatch && request.method === 'POST') {
    requireRole(profile, ADMIN_ROLES);

    const courseId = decodeURIComponent(componentReviewMatch[1]);
    const componentKey = componentKeyOrThrow(
      decodeURIComponent(componentReviewMatch[2])
    );
    const definition = componentDefinitionFor(componentKey);
    const course = await getDoc(env, 'courses', courseId);

    if (!course) throw httpError('Course not found.', 404);

    if (
      profile.role !== 'Super Admin' &&
      !sameDepartment(profile.department, course.department)
    ) {
      throw httpError('You cannot review another department component.', 403);
    }

    const record = await getDoc(
      env,
      'gradeComponents',
      componentDocId(courseId, componentKey)
    );

    if (!record) {
      throw httpError('Component submission not found.', 404);
    }

    const decision = String(body.decision || '').trim().toLowerCase();
    const note = String(body.note || '').trim().slice(0, 500);

    if (['approve', 'approved'].includes(decision)) {
      if (record.status !== COMPONENT_STATUS.PENDING_REVIEW) {
        throw httpError(
          'Only a pending component can be approved.',
          409
        );
      }

      const reviewMeta = await getDocWithMeta(
        env,
        'gradeComponents',
        componentDocId(courseId, componentKey)
      );

      await putDocWithPrecondition(
        env,
        'gradeComponents',
        componentDocId(courseId, componentKey),
        {
          status: COMPONENT_STATUS.APPROVED,
          reviewedBy: profile.uid,
          reviewedAt: { __serverTimestamp: true },
          reviewNote: note,
          updatedBy: profile.uid,
          updatedAt: { __serverTimestamp: true }
        },
        reviewMeta?.updateTime || null
      );

      await writeAudit(env, profile, 'APPROVE_GRADE_COMPONENT', {
        courseId,
        componentKey,
        version: Number(record.version || 0)
      });

      return json({
        success: true,
        status: COMPONENT_STATUS.APPROVED,
        componentKey
      });
    }

    if (
      ['return', 'returned', 'revision', 'revision_required'].includes(
        decision
      )
    ) {
      if (
        ![
          COMPONENT_STATUS.PENDING_REVIEW,
          COMPONENT_STATUS.APPROVED,
          COMPONENT_STATUS.PUBLISHED
        ].includes(record.status)
      ) {
        throw httpError(
          'This component cannot be returned for revision in its current state.',
          409
        );
      }

      const reviewMeta = await getDocWithMeta(
        env,
        'gradeComponents',
        componentDocId(courseId, componentKey)
      );

      await putDocWithPrecondition(
        env,
        'gradeComponents',
        componentDocId(courseId, componentKey),
        {
          status: COMPONENT_STATUS.REVISION_REQUIRED,
          reviewedBy: profile.uid,
          reviewedAt: { __serverTimestamp: true },
          reviewNote: note || `${definition.title} returned for revision.`,
          updatedBy: profile.uid,
          updatedAt: { __serverTimestamp: true }
        },
        reviewMeta?.updateTime || null
      );

      await writeAudit(env, profile, 'RETURN_GRADE_COMPONENT', {
        courseId,
        componentKey,
        note
      });

      return json({
        success: true,
        status: COMPONENT_STATUS.REVISION_REQUIRED,
        componentKey
      });
    }

    throw httpError('Review decision must be approve or return.', 400);
  }

  // PUBLISH ONE COMPONENT FOR THE WHOLE COURSE BATCH
  const componentPublishMatch = url.pathname.match(
    /^\/api\/components\/([^/]+)\/([^/]+)\/publish$/
  );

  if (componentPublishMatch && request.method === 'POST') {
    requireRole(profile, ADMIN_ROLES);

    const courseId = decodeURIComponent(componentPublishMatch[1]);
    const componentKey = componentKeyOrThrow(
      decodeURIComponent(componentPublishMatch[2])
    );
    const definition = componentDefinitionFor(componentKey);
    const course = await getDoc(env, 'courses', courseId);

    if (!course) throw httpError('Course not found.', 404);

    if (
      profile.role !== 'Super Admin' &&
      !sameDepartment(profile.department, course.department)
    ) {
      throw httpError('You cannot publish another department component.', 403);
    }

    const meta = await getDocWithMeta(
      env,
      'gradeComponents',
      componentDocId(courseId, componentKey)
    );

    if (!meta) {
      throw httpError('Component submission not found.', 404);
    }

    const record = meta.data;

    if (record.status === COMPONENT_STATUS.PUBLISHED) {
      return json({
        success: true,
        alreadyPublished: true,
        published: Number(record.studentCount || 0),
        componentKey
      });
    }

    if (record.status !== COMPONENT_STATUS.APPROVED) {
      throw httpError(
        `${definition.title} must be approved before it can be published.`,
        409
      );
    }

    const students = Array.isArray(record.students)
      ? record.students
      : [];

    if (!students.length) {
      throw httpError(
        'This component has no student marks to publish.',
        409
      );
    }

    const enrollments = await queryDocs(env, 'courseEnrollments', [
      eq('courseId', courseId),
      eq('status', 'approved')
    ]);

    // Component-level publication validates its own batch. Whole-course
    // final results are produced later by finalizeCourseIfReady once all six
    // components are published, so results documents must not gate publishes.
    const enrolledUids = new Set(
      enrollments.map(item => item.studentUid).filter(Boolean)
    );
    const batchUids = new Set(
      students.map(item => item.studentUid).filter(Boolean)
    );

    const distinctBatchCount = students.filter(
      item => item.studentUid
    ).length;

    if (batchUids.size !== distinctBatchCount) {
      throw httpError(
        'Duplicate student marks were found in this component batch.',
        409
      );
    }

    for (const uid of batchUids) {
      if (!enrolledUids.has(uid)) {
        throw httpError(
          'A submitted component mark belongs to an unapproved student.',
          409
        );
      }
    }

    for (const student of students) {
      const marks = Number(student.marks);
      if (
        !student.studentUid ||
        !Number.isFinite(marks) ||
        marks < 0 ||
        marks > definition.maxMarks
      ) {
        throw httpError(
          'A submitted component mark is invalid. Return the component for revision.',
          409
        );
      }
    }

    const version = Number(record.version || 1);

    const { writes, atomicallyIncludeStatus } = buildComponentPublishWrites({
      course,
      componentKey,
      definition,
      students,
      version,
      actor: profile,
    });

    if (writes.length > MAX_FIRESTORE_COMMIT_WRITES) {
      throw httpError(
        'Component batch exceeds the 500-write atomic publication limit. Split the batch before publishing.',
        400
      );
    }

    // When the marks plus the component status fit in one Firestore
    // transaction, publication is a single atomic commit. At the transaction
    // limit (500 writes) the mark writes themselves are the atomic publication
    // and the component status is updated immediately afterwards.
    await commitDocs(env, writes);

    if (!atomicallyIncludeStatus) {
      try {
        await putDocWithPrecondition(
          env,
          'gradeComponents',
          componentDocId(courseId, componentKey),
          {
            status: COMPONENT_STATUS.PUBLISHED,
            publishedBy: profile.uid,
            publishedAt: { __serverTimestamp: true },
            updatedBy: profile.uid,
            updatedAt: { __serverTimestamp: true },
          },
          meta.updateTime
        );
      } catch (error) {
        // A concurrent publish may have completed first. Re-read to confirm.
        const latest = await getDoc(
          env,
          'gradeComponents',
          componentDocId(courseId, componentKey)
        );

        if (latest?.status !== COMPONENT_STATUS.PUBLISHED) {
          throw error;
        }
      }
    }

    await writeAudit(env, profile, 'PUBLISH_GRADE_COMPONENT', {
      courseId,
      componentKey,
      publishedCount: students.length,
      version,
    });

    const finalization = await finalizeCourseIfReady(env, course);

    return json({
      success: true,
      published: students.length,
      componentKey,
      status: COMPONENT_STATUS.PUBLISHED,
      finalized: finalization.finalized,
      finalizedResults: finalization.results || 0,
      skippedStudents: finalization.skipped || 0,
      missingComponents: finalization.missing || [],
    });
  }

  // STUDENT PUBLISHED COMPONENTS (only published projection is exposed)
  if (
    url.pathname === '/api/student/component-results' &&
    request.method === 'GET'
  ) {
    requireRole(profile, [...STUDENT_ROLES]);

    const marks = await queryDocs(env, 'publishedComponentMarks', [
      eq('studentUid', profile.uid)
    ]);

    return json({
      success: true,
      components: marks.filter(
        mark => mark.status === COMPONENT_STATUS.PUBLISHED
      )
    });
  }

  // SUBMIT COURSE GRADES
  if (
    url.pathname === '/api/workflow/submit' &&
    request.method === 'POST'
  ) {
    const courseId = validateText(
      body.courseId,
      'Course ID',
      128
    );

    requireRole(profile, COMPONENT_SUBMIT_ROLES);

    const course = await assignedCourse(
      env,
      profile,
      courseId,
      false
    );

    const assessments = await queryDocs(
      env,
      'assessments',
      [
        eq('courseId', courseId),
        eq('status', 'active')
      ]
    );

    if (!assessments.length) {
      throw httpError('Create assessments before submitting grades.', 409);
    }

    for (const assessment of assessments) {
      validateAssessment(assessment);

      if (
        !sameDepartment(
          assessment.department,
          course.department
        ) ||
        String(assessment.semester) !==
          String(course.semester)
      ) {
        throw httpError(`Assessment ${assessment.title || assessment.id} does not match the course.`, 409);
      }
    }

    // Enforce the fixed 100-mark structure (no duplicates, no extra components).
    const seenKeys = new Set();
    for (const assessment of assessments) {
      const type = String(assessment.type || '').toLowerCase();
      const title = normalizeAssessmentTitle(assessment.title);
      let key = type;
      if (type === 'quiz') {
        key = 'ct';
      }
      if (!['final', 'midterm', 'attendance', 'assignment', 'ct', 'presentation'].includes(key)) {
        throw httpError(
          `Unsupported assessment component "${assessment.title || assessment.id}". Use Final, Midterm, Attendance, Assignment, CT, or Presentation.`,
          409
        );
      }
      if (seenKeys.has(key)) {
        throw httpError(
          `Duplicate assessment component detected (${assessment.title || assessment.id}). Remove duplicates before submitting.`,
          409
        );
      }
      seenKeys.add(key);
    }

    // Attendance is always calculated from the recorded class attendance,
    // never typed by hand. Ensure the fixed 5-mark attendance assessment
    // exists exactly once per course.
    let attendanceAssessment = assessments.find(
      item => String(item.type).toLowerCase() === 'attendance'
    );

    if (!attendanceAssessment) {
      const attendanceId = await stableDocumentId(
        'attendance',
        courseId
      );

      attendanceAssessment = {
        id: attendanceId,
        courseId,
        courseCode: course.code || '',
        courseTitle: course.title || '',
        department: course.department,
        semester: course.semester,
        teacherUid: course.teacherUid || profile.uid,
        title: 'Attendance',
        type: 'attendance',
        maxMarks: FIXED_WEIGHTS.attendance,
        weightage: FIXED_WEIGHTS.attendance,
        description: 'Automatically calculated from class attendance records.',
        assessmentKey: 'attendance_v1',
        status: 'active',
        createdAt: { __serverTimestamp: true },
        updatedAt: { __serverTimestamp: true }
      };

      await putDoc(
        env,
        'assessments',
        attendanceId,
        attendanceAssessment
      );

      assessments.push(attendanceAssessment);
    }

    const attendanceConfigIssues = [];
    if (attendanceAssessment.status !== 'active') {
      attendanceConfigIssues.push(`status=${String(attendanceAssessment.status ?? 'missing')}`);
    }
    if (Number(attendanceAssessment.maxMarks) !== FIXED_WEIGHTS.attendance) {
      attendanceConfigIssues.push(`maxMarks=${String(attendanceAssessment.maxMarks ?? 'missing')}`);
    }
    if (Number(attendanceAssessment.weightage) !== FIXED_WEIGHTS.attendance) {
      attendanceConfigIssues.push(`weightage=${String(attendanceAssessment.weightage ?? 'missing')}`);
    }
    if (attendanceConfigIssues.length) {
      throw httpError(
        `Attendance assessment must be active and use the fixed 5-mark / 5% configuration. Found: ${attendanceConfigIssues.join(', ')}. Expected: status=active, maxMarks=5, weightage=5.`,
        409
      );
    }

    const weightTotal = assessments.reduce(
      (sum, item) =>
        sum + Number(item.weightage),
      0
    );

    if (
      Math.abs(weightTotal - 100) > 0.01
    ) {
      throw httpError(`Assessment weightage must total 100%. Current total: ${weightTotal}%.`, 409);
    }

    const enrollments = await queryDocs(
      env,
      'courseEnrollments',
      [
        eq('courseId', courseId),
        eq('status', 'approved')
      ]
    );

    if (!enrollments.length) {
      throw httpError('No approved students found for this course.', 409);
    }

    const [
      allMarks,
      studentProfiles,
      existingResults,
      legacyCourseResults,
      attendanceRecords,
      gradeScale
    ] = await Promise.all([
      queryDocs(
        env,
        'assessmentMarks',
        [eq('courseId', courseId)]
      ),

      (async () => {
        const ids = [
          ...new Set(
            enrollments
              .map(item => item.studentId)
              .filter(Boolean)
          )
        ];

        const chunks = [];

        for (
          let index = 0;
          index < ids.length;
          index += 30
        ) {
          chunks.push(
            ...await queryDocs(
              env,
              'users',
              [
                oneOf(
                  'studentId',
                  ids.slice(index, index + 30)
                )
              ]
            )
          );
        }

        return chunks;
      })(),

      queryDocs(
        env,
        'results',
        [eq('courseId', courseId)]
      ),

      queryDocs(
        env,
        'results',
        [eq('courseCode', course.code || '')]
      ),

      queryDocs(
        env,
        'attendance',
        [eq('courseId', courseId)]
      ),

      activeGradeScale(env)
    ]);

    const attendanceByUid = new Map();

    for (const record of attendanceRecords) {
      if (!record.studentUid) continue;

      const entry =
        attendanceByUid.get(record.studentUid) || {
          total: 0,
          present: 0
        };

      entry.total += 1;

      if (
        record.isPresent === true ||
        record.attendanceStatus === 'Present'
      ) {
        entry.present += 1;
      }

      attendanceByUid.set(
        record.studentUid,
        entry
      );
    }

    const marksByKey = new Map(
      allMarks.map(item => [
        `${item.assessmentId}_${item.studentUid}`,
        item
      ])
    );

    const profilesByUid = new Map(
      studentProfiles.map(item => [
        item.id,
        item
      ])
    );

    const resultsByUid = new Map(
      existingResults.map(item => [
        item.studentUid,
        item
      ])
    );

    const writes = [];
    let submittedStudentCount = 0;

    for (const enrollment of enrollments) {
      const studentUid = enrollment.studentUid;

      if (!studentUid) {
        throw httpError('An approved enrollment has no student UID.', 409);
      }

      if (
        enrollment.courseId &&
        enrollment.courseId !== courseId
      ) {
        throw httpError('An enrollment references the wrong course.', 409);
      }

      const studentProfile = profilesByUid.get(
        studentUid
      );

      const duplicateStudentIds =
        studentProfiles.filter(
          item =>
            item.studentId === enrollment.studentId
        );

      if (
        !enrollment.studentId ||
        duplicateStudentIds.length !== 1
      ) {
        throw httpError(`Student ID ${enrollment.studentId || '(missing)'} is not unique; contact the administrator.`, 409);
      }

      if (
        !studentProfile ||
        !STUDENT_ROLES.has(studentProfile.role) ||
        !sameDepartment(
          studentProfile.department,
          course.department
        ) ||
        String(studentProfile.semester) !==
          String(course.semester)
      ) {
        throw httpError(`Student ${enrollment.studentId} no longer matches this course department and semester.`, 409);
      }

      if (
        enrollment.department &&
        !sameDepartment(
          enrollment.department,
          course.department
        )
      ) {
        throw httpError(`Student ${enrollment.studentId} has a mismatched enrollment department.`, 409);
      }

      if (
        enrollment.semester !== undefined &&
        enrollment.semester !== null &&
        String(enrollment.semester) !==
          String(course.semester)
      ) {
        throw httpError(`Student ${enrollment.studentId} has a mismatched enrollment semester.`, 409);
      }

      const components = [];
      let weightedTotal = 0;

      for (const assessment of assessments) {
        const isAttendance =
          String(assessment.type).toLowerCase() ===
          'attendance';

        const mark = marksByKey.get(
          `${assessment.id}_${studentUid}`
        );

        if (!isAttendance) {
          if (
            !mark ||
            mark.markStatus === 'incomplete'
          ) {
            throw httpError(`Marks are incomplete for ${enrollment.studentName || enrollment.studentId} (${assessment.title}).`, 409);
          }

          if (
            mark.assessmentId !== assessment.id ||
            mark.studentUid !== studentUid ||
            mark.courseId !== courseId
          ) {
            throw httpError('An assessment mark references an invalid student or course.', 409);
          }
        }

        const maxMarks = Number(
          assessment.maxMarks
        );

        const weightage = Number(
          assessment.weightage
        );

        let score;
        let markStatus;

        if (isAttendance) {
          const record =
            attendanceByUid.get(studentUid) || {
              total: 0,
              present: 0
            };

          const attendancePercent =
            record.total > 0
              ? (record.present * 100) / record.total
              : 0;

          const attendance = attendanceMarkForPercent(
            attendancePercent,
            record.total
          );
          score = attendance.score;
          markStatus = attendance.markStatus;

          writes.push({
            collection: 'assessmentMarks',
            id: `${assessment.id}_${studentUid}`,
            data: {
              assessmentId: assessment.id,
              courseId,
              studentUid,
              studentId: enrollment.studentId,
              studentName:
                studentProfile.name ||
                enrollment.studentName ||
                '',
              department: course.department,
              semester: course.semester,
              teacherUid:
                assessment.teacherUid ||
                course.teacherUid ||
                profile.uid,
              marks: score,
              maxMarks,
              markStatus,
              attendancePercent:
                Math.round(attendancePercent * 100) / 100,
              attendanceClasses: record.total,
              remarks:
                record.total > 0
                  ? 'Automatically calculated from class attendance.'
                  : 'Attendance not finalized: no attendance records found.',
              updatedBy: profile.uid,
              updatedAt: { __serverTimestamp: true }
            }
          });
        } else {
          score = mark.markStatus === 'absent'
            ? 0
            : Number(mark.marks);
          markStatus = mark.markStatus;
        }

        if (
          !['present', 'absent'].includes(
            markStatus
          ) ||
          !Number.isFinite(score) ||
          score < 0 ||
          score > maxMarks ||
          (!isAttendance && Number(mark.maxMarks) !== maxMarks)
        ) {
          throw httpError('Invalid marks found. Please review marks before submitting.', 409);
        }

        const contribution =
          (score / maxMarks) * weightage;

        weightedTotal += contribution;

        components.push({
          assessmentId: assessment.id,
          title: assessment.title,
          type: assessment.type,
          marks: score,
          maxMarks,
          weightage,
          weightedScore:
            Math.round(contribution * 100) / 100,
          markStatus
        });
      }

      // Derive canonical per-component scores for the student dashboard.
      const byType = (t) => components.filter(c => String(c.type).toLowerCase() === t);
      const byTitle = (t) => components.find(c => normalizeAssessmentTitle(c.title) === t);
      const attendanceComp = byType('attendance')[0];
      const midtermComp = byType('midterm')[0];
      const finalComp = byType('final')[0];
      const assignmentComp = byType('assignment')[0];
      const ctComp = byType('quiz') || byTitle('ct') || byTitle('ct1') || byTitle('classtest1') || byTitle('classtest01') || byTitle('ct2') || byTitle('classtest2') || byTitle('classtest02') || byTitle('classquiz');
      const presentationComp = byType('presentation') || byTitle('presentation');

      const percentage =
        Math.round(weightedTotal * 100) / 100;

      const grade = gradeFor(
        percentage,
        gradeScale
      );

      const resultId =
        `${courseId}_${studentUid}`;

      const existing = resultsByUid.get(
        studentUid
      );

      if (
        existing &&
        [
          'submitted',
          'under_review',
          'approved',
          'published'
        ].includes(existing.status)
      ) {
        throw httpError(`A result for ${enrollment.studentName || enrollment.studentId} is already ${existing.status}.`, 409);
      }

      const legacyExisting =
        legacyCourseResults.find(
          item =>
            item.studentId === enrollment.studentId &&
            String(item.semester) ===
              String(course.semester) &&
            item.id !== resultId &&
            (
              item.status === 'published' ||
              (
                !item.status &&
                item.publishedAt
              )
            )
        );

      if (legacyExisting) {
        throw httpError(`A previously published result already exists for ${enrollment.studentName || enrollment.studentId} in this course.`, 409);
      }

      writes.push({
        collection: 'results',
        id: resultId,
        data: {
          studentUid,
          studentId: enrollment.studentId,
          studentName:
            studentProfile.name ||
            enrollment.studentName ||
            '',
          department: course.department,
          semester: course.semester,
          courseId,
          courseCode: course.code || '',
          courseTitle: course.title || '',
          credits: Number(course.credits || 3),
          totalMarks: percentage,
          maxMarks: 100,
          percentage,
          letterGrade: grade.letter,
          gradePoint: grade.point,
          gradeScaleSnapshot: gradeScale,
          assessments: components,
          attendanceScore: Number(attendanceComp?.marks ?? 0),
          midtermScore: Number(midtermComp?.marks ?? 0),
          finalExamScore: Number(finalComp?.marks ?? 0),
          assignmentScore: Number(assignmentComp?.marks ?? 0),
          classTestScore: Number(ctComp?.marks ?? 0),
          presentationScore: Number(presentationComp?.marks ?? 0),
          hasAllRequiredComponents: true,
          status: 'submitted',
          submittedBy: profile.uid,
          submittedAt: {
            __serverTimestamp: true
          },
          updatedAt: {
            __serverTimestamp: true
          },
          reviewedBy: null,
          reviewedAt: null,
          reviewNote: '',
          reviewStartedBy: null,
          reviewStartedAt: null
        }
      });

      submittedStudentCount += 1;
    }

    await commitDocs(env, writes);

    await writeAudit(
      env,
      profile,
      'SUBMIT_COURSE_GRADES',
      {
        courseId,
        studentCount: submittedStudentCount
      }
    );

    return json({
      success: true,
      submitted: submittedStudentCount,
      status: 'submitted'
    });
  }

  // START RESULT REVIEW
  const startReviewMatch = url.pathname.match(
    /^\/api\/results\/([^/]+)\/start-review$/
  );

  if (
    startReviewMatch &&
    request.method === 'POST'
  ) {
    requireRole(
      profile,
      ADMIN_ROLES
    );

    const resultId = decodeURIComponent(
      startReviewMatch[1]
    );

    const result = await getDoc(
      env,
      'results',
      resultId
    );

    if (!result) {
      throw httpError(
        'Result not found.',
        404
      );
    }

    if (
      profile.role !== 'Super Admin' &&
      !sameDepartment(
        profile.department,
        result.department
      )
    ) {
      throw httpError(
        'You cannot review another department result.',
        403
      );
    }

    if (result.status !== 'submitted') {
      throw httpError(
        'Only submitted results can enter review.',
        409
      );
    }

    await putDoc(
      env,
      'results',
      resultId,
      {
        status: 'under_review',
        reviewStartedBy: profile.uid,
        reviewStartedAt: {
          __serverTimestamp: true
        }
      }
    );

    await writeAudit(
      env,
      profile,
      'START_RESULT_REVIEW',
      {
        resultId,
        courseId: result.courseId,
        studentUid: result.studentUid
      }
    );

    return json({
      success: true,
      status: 'under_review'
    });
  }

  // APPROVE OR RETURN RESULT
  const reviewMatch = url.pathname.match(
    /^\/api\/results\/([^/]+)\/review$/
  );

  if (
    reviewMatch &&
    request.method === 'POST'
  ) {
    requireRole(
      profile,
      ADMIN_ROLES
    );

    const resultId = decodeURIComponent(
      reviewMatch[1]
    );

    const result = await getDoc(
      env,
      'results',
      resultId
    );

    if (!result) {
      throw httpError(
        'Result not found.',
        404
      );
    }

    if (
      profile.role !== 'Super Admin' &&
      !sameDepartment(
        profile.department,
        result.department
      )
    ) {
      throw httpError(
        'You cannot review another department result.',
        403
      );
    }

    if (result.status !== 'under_review') {
      throw httpError(
        'Start the review before approving or returning this result.',
        409
      );
    }

    const decision = String(
      body.decision || ''
    ).toLowerCase();

    if (
      !['approve', 'return'].includes(decision)
    ) {
      throw httpError('Decision must be approve or return.', 400);
    }

    const nextStatus =
      decision === 'approve'
        ? 'approved'
        : 'draft';

    await putDoc(
      env,
      'results',
      resultId,
      {
        status: nextStatus,
        reviewedBy: profile.uid,
        reviewedAt: {
          __serverTimestamp: true
        },
        reviewNote: String(
          body.note || ''
        ).trim().slice(0, 500)
      }
    );

    await writeAudit(
      env,
      profile,
      decision === 'approve'
        ? 'APPROVE_RESULT'
        : 'RETURN_RESULT',
      {
        resultId,
        courseId: result.courseId,
        studentUid: result.studentUid
      }
    );

    return json({
      success: true,
      status: nextStatus
    });
  }

  // PUBLISH COURSE RESULTS
  if (
    url.pathname === '/api/results/publish' &&
    request.method === 'POST'
  ) {
    requireRole(
      profile,
      ADMIN_ROLES
    );

    const courseId = validateText(
      body.courseId,
      'Course ID',
      128
    );

    const course = await getDoc(
      env,
      'courses',
      courseId
    );

    if (!course) {
      throw httpError(
        'Course not found.',
        404
      );
    }

    if (
      profile.role !== 'Super Admin' &&
      !sameDepartment(
        profile.department,
        course.department
      )
    ) {
      throw httpError(
        'You cannot publish another department result.',
        403
      );
    }

    const [courseResults, approvedEnrollments] = await Promise.all([
      queryDocs(
        env,
        'results',
        [eq('courseId', courseId)]
      ),
      queryDocs(
        env,
        'courseEnrollments',
        [
          eq('courseId', courseId),
          eq('status', 'approved')
        ]
      )
    ]);

    const componentRecords = await queryDocs(
      env,
      'gradeComponents',
      [eq('courseId', courseId)]
    );

    if (
      componentRecords.length &&
      !COMPONENT_ORDER.every(key =>
        componentRecords.some(
          component =>
            component.componentKey === key &&
            component.status === COMPONENT_STATUS.PUBLISHED
        )
      )
    ) {
      throw httpError(
        'Grade components must be published individually. Publish every component before publishing final course results.',
        409
      );
    }

    assertCompleteCourseResults(courseResults, approvedEnrollments);

    for (const result of courseResults) {
      if (
        !sameDepartment(
          result.department,
          course.department
        ) ||
        String(result.semester) !==
          String(course.semester)
      ) {
        throw httpError('A result does not match the selected course.', 409);
      }
    }

    if (
      courseResults.some(
        result => result.status !== 'approved'
      )
    ) {
      throw httpError(
        'Every student result must be approved before the course results can be published.',
        409
      );
    }

    const writes = courseResults.map(result => ({
      collection: 'results',
      id: result.id,
      data: {
        status: 'published',
        publishedBy: profile.uid,
        publishedAt: {
          __serverTimestamp: true
        }
      }
    }));

    await commitDocs(env, writes);

    await writeAudit(
      env,
      profile,
      'PUBLISH_COURSE_RESULTS',
      {
        courseId,
        publishedCount: writes.length
      }
    );

    return json({
      success: true,
      published: courseResults.length,
      status: 'published'
    });
  }

  // STUDENT PUBLISHED RESULTS
  if (
    url.pathname === '/api/student/results' &&
    request.method === 'GET'
  ) {
    requireRole(
      profile,
      [...STUDENT_ROLES]
    );

    const results = await queryDocs(
      env,
      'results',
      [
        eq('studentUid', profile.uid),
        eq('status', 'published')
      ]
    );

    return json({
      success: true,
      results
    });
  }

  // MIGRATE LEGACY RESULTS
  if (
    url.pathname === '/api/admin/migrate-legacy-results' &&
    request.method === 'POST'
  ) {
    requireRole(
      profile,
      ['Super Admin']
    );

    const allResults = await queryDocs(
      env,
      'results'
    );

    const legacy = allResults.filter(
      item => !item.status && item.publishedAt
    );

    if (!legacy.length) {
      return json({
        success: true,
        migrated: 0
      });
    }

    const writes = legacy.map(item => ({
      collection: 'results',
      id: item.id,
      data: {
        status: 'published',
        migratedToWorkflowAt: {
          __serverTimestamp: true
        }
      }
    }));

    await commitDocs(env, writes);

    await writeAudit(
      env,
      profile,
      'MIGRATE_LEGACY_RESULTS',
      {
        migratedCount: legacy.length
      }
    );

    return json({
      success: true,
      migrated: legacy.length
    });
  }

  // ADMIN RESULTS LIST
  if (
    url.pathname === '/api/admin/results' &&
    request.method === 'GET'
  ) {
    requireRole(
      profile,
      ADMIN_ROLES
    );

    let results;

    if (profile.role === 'Super Admin') {
      results = await queryDocs(env, 'results');
    } else {
      // Include both current result documents with a department field and
      // older/partially migrated documents reachable through department courses.
      const [departmentResults, departmentCourses] = await Promise.all([
        queryDocs(env, 'results', [
          departmentFilter('department', profile.department)
        ]),
        queryDocs(env, 'courses', [
          departmentFilter('department', profile.department)
        ])
      ]);

      const courseIds = departmentCourses
        .map(course => String(course.id || '').trim())
        .filter(Boolean);
      const courseIdChunks = [];
      for (let offset = 0; offset < courseIds.length; offset += 30) {
        courseIdChunks.push(courseIds.slice(offset, offset + 30));
      }
      const courseResultGroups = await Promise.all(
        courseIdChunks.map(courseIdChunk =>
          queryDocs(env, 'results', [oneOf('courseId', courseIdChunk)])
        )
      );
      const unique = new Map();
      for (const result of [...departmentResults, ...courseResultGroups.flat()]) {
        if (result.id) unique.set(result.id, result);
      }
      results = [...unique.values()];
    }

    results.sort((a, b) =>
      String(b.submittedAt || b.publishedAt || '').localeCompare(
        String(a.submittedAt || a.publishedAt || '')
      )
    );

    return json({
      success: true,
      results
    });
  }

  return fail(
    'Endpoint not found.',
    404
  );
}

export default {
  async fetch(request, env) {
    const corsHeaders = {
      'access-control-allow-origin':
        env.CORS_ORIGIN || '*',
      'access-control-allow-methods':
        'GET,POST,OPTIONS',
      'access-control-allow-headers':
        'Authorization,Content-Type',
      'access-control-max-age':
        '86400'
    };

    try {
      const response = await handle(
        request,
        env
      );

      const headers = new Headers(
        response.headers
      );

      for (
        const [key, value]
        of Object.entries(corsHeaders)
      ) {
        headers.set(key, value);
      }

      return new Response(
        response.body,
        {
          status: response.status,
          headers
        }
      );
    } catch (error) {
      console.error(
        'Grade Worker Runtime Error:',
        error?.stack || error?.message || String(error)
      );

      const status =
        Number.isInteger(error.status) &&
        error.status >= 400 &&
        error.status <= 599
          ? error.status
          : 500;

      const message = status >= 500
        ? 'Internal server error. Please try again later.'
        : error.message || 'Request failed.';

      const headers = new Headers(
        corsHeaders
      );

      headers.set(
        'content-type',
        'application/json; charset=utf-8'
      );

      return new Response(
        JSON.stringify({
          success: false,
          error: message
        }),
        {
          status,
          headers
        }
      );
    }
  }
};
