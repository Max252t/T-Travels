import 'dart:async';
import 'dart:convert';
import 'dart:io' show TlsException;

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../domain/auth_failure.dart';
import '../domain/auth_models.dart';

class AuthApi {
  AuthApi(this.baseUri, this._transport);

  final Uri baseUri;
  final http.Client _transport;
  static const _timeout = Duration(seconds: 15);

  Future<AuthUser> register({
    required String name,
    required String email,
    required String password,
    RegistrationAvatar? avatar,
  }) async {
    final fields = {'name': name, 'email': email, 'password': password};
    final uri = baseUri.resolve('api/v1/auth/register');
    if (avatar == null) {
      final body = jsonEncode(fields);
      if (utf8.encode(body).length > 4 * 1024) {
        throw const AuthFailure('REQUEST_TOO_LARGE');
      }
      return _decode(await _send(_json(uri, body), 201), AuthUser.fromJson);
    }

    final request = http.MultipartRequest('POST', uri)
      // Filename-free UTF-8 parts omit the Content-Transfer-Encoding that
      // MultipartRequest.fields adds for non-ASCII values.
      ..files.addAll(
        fields.entries.map(
          (field) => http.MultipartFile.fromString(field.key, field.value),
        ),
      )
      ..files.add(
        http.MultipartFile.fromBytes(
          'avatar',
          avatar.bytes,
          filename: avatar.filename,
          contentType: MediaType('image', avatar.subtype),
        ),
      );
    return _decode(await _send(request, 201), AuthUser.fromJson);
  }

  Future<AuthTokens> login(String email, String password) async => _decode(
    await _post('login', {'email': email, 'password': password}, 200),
    AuthTokens.fromJson,
  );

  Future<AuthTokens> refresh(String token) async => _decode(
    await _post('refresh', {'refresh_token': token}, 200),
    AuthTokens.fromJson,
  );

  Future<void> logout(String token) async {
    await _post('logout', {'refresh_token': token}, 204);
  }

  Future<AuthUser> currentUser(http.Client client) async {
    final request = http.Request('GET', baseUri.resolve('api/v1/users/me'));
    return _decode(
      await _send(request, 200, client: client),
      AuthUser.fromJson,
    );
  }

  Future<http.Response> _post(
    String action,
    Map<String, String> fields,
    int success,
  ) => _send(
    _json(baseUri.resolve('api/v1/auth/$action'), jsonEncode(fields)),
    success,
  );

  http.Request _json(Uri uri, String body) => http.Request('POST', uri)
    ..headers['content-type'] = 'application/json; charset=utf-8'
    ..body = body;

  Future<http.Response> _send(
    http.BaseRequest request,
    int success, {
    http.Client? client,
  }) async {
    request.followRedirects = false;
    final http.Response response;
    try {
      final responseFuture = (client ?? _transport)
          .send(request)
          .then(http.Response.fromStream);
      // A profile request may include the refresh round trip.
      response = await responseFuture.timeout(
        client == null ? _timeout : _timeout * 3,
      );
    } on TimeoutException {
      throw const AuthFailure('NETWORK');
    } on http.ClientException {
      throw const AuthFailure('NETWORK');
    } on TlsException {
      throw const AuthFailure('NETWORK');
    }
    if (response.statusCode == success) return response;

    var code = 'HTTP_ERROR';
    try {
      if (jsonDecode(utf8.decode(response.bodyBytes)) case {
        'error': {'code': final String errorCode},
      }) {
        code = errorCode;
      }
    } on FormatException {
      // An upstream error can return an empty body or HTML.
    }
    throw AuthFailure(code, statusCode: response.statusCode);
  }

  T _decode<T>(http.Response response, T Function(Object?) parse) {
    try {
      return parse(jsonDecode(utf8.decode(response.bodyBytes)));
    } on FormatException {
      throw const AuthFailure('INVALID_RESPONSE');
    }
  }
}
