/// Normalizes course-code display without altering legitimate course codes.
///
/// Only removes an accidental trailing "A^" artifact (with optional preceding
/// whitespace). No other characters are added or removed.
String normalizeCourseCode(String raw) {
  var code = raw.trim();
  if (code.isEmpty) return code;
  code = code.replaceAll(RegExp(r'(?:\s*A\^)+$'), '').trimRight();
  return code;
}
