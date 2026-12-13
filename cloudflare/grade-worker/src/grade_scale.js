export const GRADE_SCALE = [
  { min: 80, letter: 'A+', point: 4.00 },
  { min: 75, letter: 'A', point: 3.75 },
  { min: 70, letter: 'A-', point: 3.50 },
  { min: 65, letter: 'B+', point: 3.25 },
  { min: 60, letter: 'B', point: 3.00 },
  { min: 55, letter: 'B-', point: 2.75 },
  { min: 50, letter: 'C+', point: 2.50 },
  { min: 45, letter: 'C', point: 2.25 },
  { min: 40, letter: 'D', point: 2.00 },
  { min: 0, letter: 'F', point: 0.00 },
];

export function gradeFor(percentage, scale = GRADE_SCALE) {
  const rounded = Math.round(Number(percentage) * 100) / 100;

  if (!Number.isFinite(rounded) || rounded < 0 || rounded > 100) {
    throw new Error('Invalid percentage for grade calculation.');
  }

  if (!Array.isArray(scale) || scale.length === 0) {
    throw new Error('Grade scale is empty.');
  }

  const ordered = [...scale].sort((a, b) => b.min - a.min);

  return ordered.find((item) => rounded >= item.min)
    || ordered[ordered.length - 1];
}