import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:t_travels/features/auth/application/auth_session.dart';
import 'package:t_travels/features/auth/domain/auth_models.dart';
import 'package:t_travels/features/auth/domain/token_store.dart';

final testBaseUri = Uri.parse('https://api.example.test/');
final initialTokens = AuthTokens(
  accessToken: 'first-access',
  refreshToken: 'a' * 43,
);
final rotatedTokens = AuthTokens(
  accessToken: 'new-access',
  refreshToken: 'b' * 43,
);
const testUser = {
  'id': 'd39239ca-439a-4f60-af05-b3eee9373767',
  'email': 'roma@example.com',
  'name': 'Рома',
};

http.Response jsonResponse(int status, Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response tokenResponse(AuthTokens tokens) => jsonResponse(200, {
  ...tokens.toJson(),
  'expires_in': 900,
  'token_type': 'Bearer',
});

http.Response errorResponse(int status, String code) => jsonResponse(status, {
  'error': {'code': code, 'message': code},
});

http.Response noContent() => http.Response('', 204);

class MemoryTokenStore implements TokenStore {
  MemoryTokenStore([this.tokens]);

  AuthTokens? tokens;
  int writes = 0;
  int clears = 0;

  @override
  Future<AuthTokens?> read() async => tokens;

  @override
  Future<void> write(AuthTokens value) async {
    writes++;
    tokens = value;
  }

  @override
  Future<void> clear() async {
    clears++;
    tokens = null;
  }
}

AuthSession testSession(MockClientHandler handle, {TokenStore? store}) =>
    AuthSession(
      baseUri: testBaseUri,
      transport: MockClient(handle),
      store: store ?? MemoryTokenStore(),
    );
