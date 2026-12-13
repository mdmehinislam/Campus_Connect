/// Normalizes a Campus Connect department for equivalence checks.
///
/// `CSE` and `BSc in CSE` represent the same academic department (the same
/// alias used by the Firestore rules and CampusProvider). Case, surrounding
/// whitespace and punctuation are ignored. No other department is aliased.
String normalizeDepartment(String value) {
  final cleaned =
      value.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  return cleaned == 'bscincse' ? 'cse' : cleaned;
}

/// Whether two department values identify the same department.
///
/// `All` is a notice scope, not a department, so this returns false for it;
/// callers that treat `All` as visible must check that explicitly.
bool isSameDepartment(String first, String second) {
  final a = normalizeDepartment(first);
  final b = normalizeDepartment(second);
  if (a.isEmpty || b.isEmpty || a == 'all' || b == 'all') return false;
  return a == b;
}
