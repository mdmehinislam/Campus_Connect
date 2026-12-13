import test from 'node:test';
import assert from 'node:assert/strict';
import { assertCompleteCourseResults } from '../src/index.js';

test('publishing accepts results matching every approved enrollment', () => {
  assert.doesNotThrow(() => assertCompleteCourseResults(
    [{ studentUid: 'student-a' }, { studentUid: 'student-b' }],
    [{ studentUid: 'student-a' }, { studentUid: 'student-b' }],
  ));
});

test('publishing rejects a missing student result', () => {
  assert.throws(
    () => assertCompleteCourseResults(
      [{ studentUid: 'student-a' }],
      [{ studentUid: 'student-a' }, { studentUid: 'student-b' }],
    ),
    /incomplete or do not match/i,
  );
});

test('publishing rejects duplicate or missing enrollment identities', () => {
  assert.throws(
    () => assertCompleteCourseResults(
      [{ studentUid: 'student-a' }],
      [{ studentUid: 'student-a' }, { studentUid: 'student-a' }],
    ),
    /incomplete or do not match/i,
  );
});
