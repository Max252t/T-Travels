import 'package:http/http.dart' as http;

import '../domain/auth_models.dart';

typedef SessionSnapshot = ({int generation, AuthTokens tokens});

class AuthenticatedClient extends http.BaseClient {
  AuthenticatedClient(
    this._transport,
    this._baseUri,
    this._session,
    this._refresh,
  );

  final http.Client _transport;
  final Uri _baseUri;
  final SessionSnapshot? Function() _session;
  final Future<SessionSnapshot?> Function(SessionSnapshot) _refresh;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final session = _session();
    if (session == null || !_isProtectedApi(request.url)) {
      return _transport.send(request);
    }

    request.headers['authorization'] = 'Bearer ${session.tokens.accessToken}';
    request.followRedirects = false;
    final retry = _copyForRetry(request);
    final response = await _transport.send(request);
    if (response.statusCode != 401) return response;

    final SessionSnapshot? renewed;
    try {
      renewed = await _refresh(session);
    } catch (_) {
      await response.stream.drain<void>();
      rethrow;
    }
    if (renewed == null || retry == null) return response;

    final rejectedBody = await response.stream.toBytes();
    final current = _session();
    if (current?.generation != session.generation) {
      return http.StreamedResponse(
        Stream.value(rejectedBody),
        response.statusCode,
        contentLength: response.contentLength,
        headers: response.headers,
        request: response.request,
        reasonPhrase: response.reasonPhrase,
      );
    }
    retry.headers['authorization'] = 'Bearer ${current!.tokens.accessToken}';
    return _transport.send(retry);
  }

  bool _isProtectedApi(Uri uri) {
    final apiPath = '${_baseUri.path}api/v1/';
    return uri.scheme == _baseUri.scheme &&
        uri.host == _baseUri.host &&
        uri.port == _baseUri.port &&
        uri.userInfo.isEmpty &&
        uri.path.startsWith(apiPath) &&
        !uri.path.startsWith('${apiPath}auth/');
  }

  http.Request? _copyForRetry(http.BaseRequest request) {
    // Only in-memory bodies can be sent again byte for byte.
    if (request is! http.Request || request is http.Abortable) return null;
    final method = request.method.toUpperCase();
    const readMethods = {'GET', 'HEAD', 'OPTIONS'};
    if (!readMethods.contains(method) &&
        (request.headers['idempotency-key']?.trim().isEmpty ?? true)) {
      return null;
    }
    return http.Request(request.method, request.url)
      ..headers.addAll(request.headers)
      ..bodyBytes = request.bodyBytes
      ..followRedirects = false
      ..persistentConnection = request.persistentConnection;
  }
}
