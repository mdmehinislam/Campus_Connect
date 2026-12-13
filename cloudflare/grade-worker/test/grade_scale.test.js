import test from 'node:test';
import assert from 'node:assert/strict';
import { GRADE_SCALE, gradeFor } from '../src/grade_scale.js';

test('default grade scale has ten bands', () => {
  assert.equal(GRADE_SCALE.length, 10);
});

test('grade boundaries map to the expected Bangladesh scale', () => {
  const cases = [
    [100, 'A+', 4.00], [80, 'A+', 4.00], [79.99, 'A', 3.75],
    [75, 'A', 3.75], [74.99, 'A-', 3.50], [70, 'A-', 3.50],
    [65, 'B+', 3.25], [60, 'B', 3.00], [55, 'B-', 2.75],
    [50, 'C+', 2.50], [45, 'C', 2.25], [40, 'D', 2.00],
    [39.99, 'F', 0.00], [0, 'F', 0.00],
  ];
  for (const [score, letter, point] of cases) {
    const actual = gradeFor(score);
    assert.equal(actual.letter, letter, `letter at ${score}%`);
    assert.equal(actual.point, point, `point at ${score}%`);
  }
});

test('percentage is rounded to two decimal places before band selection', () => {
  assert.equal(gradeFor(79.996).letter, 'A+');
  assert.equal(gradeFor(79.994).letter, 'A');
});

test('custom scale is supported', () => {
  const custom = [
    { min: 90, letter: 'A', point: 4 },
    { min: 0, letter: 'F', point: 0 },
  ];
  assert.equal(gradeFor(90, custom).letter, 'A');
  assert.equal(gradeFor(89.99, custom).letter, 'F');
});
