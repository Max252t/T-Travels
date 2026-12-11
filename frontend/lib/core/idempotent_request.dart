import 'package:http/http.dart' as http;

/// Buffered request for an endpoint whose contract makes retries safe
/// without an Idempotency-Key.
final class IdempotentRequest extends http.Request {
  IdempotentRequest(super.method, super.url);
}
