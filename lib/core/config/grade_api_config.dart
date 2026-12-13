/// Shared Cloudflare Grade Worker endpoint configuration.
///
/// Override at build time only when deploying the Worker under a new URL:
/// --dart-define=GRADE_API_BASE_URL=https://your-worker.workers.dev
class GradeApiConfig {
  GradeApiConfig._();

  static const String baseUrl = String.fromEnvironment(
    'GRADE_API_BASE_URL',
    defaultValue:
        'https://campus-connect-grade-api.hridoysheikh253.workers.dev',
  );
}
