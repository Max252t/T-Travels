import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:mime/mime.dart';
import 'package:t_travels/features/auth/application/auth_session.dart';
import 'package:t_travels/features/auth/data/secure_token_store.dart';
import 'package:t_travels/features/auth/domain/auth_failure.dart';
import 'package:t_travels/features/auth/domain/auth_models.dart';

import 'auth_test_support.dart';

void main() {
  const registrationPassword = 'пароль-123';
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGNg'
    'AAAAAgABSK+kcQAAAABJRU5ErkJggg==',
  );
  for (final withAvatar in [false, true]) {
    test(
      withAvatar
          ? 'Registers with PNG and Cyrillic fields without transfer encoding'
          : 'Registers with JSON, then logs in and reads profile',
      () async {
        final paths = <String>[];
        final store = MemoryTokenStore();
        final session = testSession(store: store, (request) async {
          final path = request.url.path;
          paths.add(path);
          switch (path) {
            case '/api/v1/auth/register':
              if (withAvatar) {
                final contentType = MediaType.parse(
                  request.headers['content-type']!,
                );
                expect(contentType.mimeType, 'multipart/form-data');
                final parts = MimeMultipartTransformer(
                  contentType.parameters['boundary']!,
                ).bind(Stream.value(request.bodyBytes));
                final fields = <String, String>{};
                var avatars = 0;
                await for (final part in parts) {
                  final disposition = part.headers['content-disposition'];
                  final bytes = await http.ByteStream(part).toBytes();
                  expect(
                    part.headers,
                    isNot(contains('content-transfer-encoding')),
                  );
                  switch (disposition) {
                    case 'form-data; name="avatar"; filename="avatar.png"':
                      expect(part.headers['content-type'], 'image/png');
                      expect(bytes, png);
                      avatars++;
                    case 'form-data; name="name"':
                    case 'form-data; name="email"':
                    case 'form-data; name="password"':
                      final name = disposition!.split('"')[1];
                      expect(fields, isNot(contains(name)));
                      fields[name] = utf8.decode(bytes);
                    default:
                      fail('Unexpected Content-Disposition: $disposition');
                  }
                }
                expect(avatars, 1);
                expect(fields, {
                  'name': 'Рома',
                  'email': 'Roma@example.com',
                  'password': registrationPassword,
                });
              } else {
                expect(
                  request.headers['content-type'],
                  startsWith('application/json'),
                );
                expect(jsonDecode(request.body), {
                  'email': 'Roma@example.com',
                  'name': 'Рома',
                  'password': registrationPassword,
                });
              }
              return jsonResponse(201, {
                ...testUser,
                'name': 'Registration name',
              });
            case '/api/v1/auth/login':
              expect(jsonDecode(request.body), {
                'email': 'roma@example.com',
                'password': registrationPassword,
              });
              return tokenResponse(initialTokens);
            case '/api/v1/users/me':
              expect(request.headers['authorization'], 'Bearer first-access');
              return jsonResponse(200, testUser);
            default:
              throw StateError('Unexpected request $path');
          }
        });
        addTearDown(session.dispose);
        await session.restore();
        await session.registerAndSignIn(
          name: ' Рома ',
          email: 'Roma@example.com',
          password: registrationPassword,
          avatar: withAvatar
              ? RegistrationAvatar(
                  bytes: png,
                  filename: 'avatar.png',
                  subtype: 'png',
                )
              : null,
        );
        expect(paths, [
          '/api/v1/auth/register',
          '/api/v1/auth/login',
          '/api/v1/users/me',
        ]);
        expect(session.phase, SessionPhase.signedIn);
        expect(session.user!.name, 'Рома');
        expect(store.tokens!.toJson(), initialTokens.toJson());
        expect(store.writes, 1);
      },
    );
  }

  test(
    'Secure storage keeps one entry and a new session restores from it',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      const storage = FlutterSecureStorage();
      final first = testSession(store: const SecureTokenStore(), (
        request,
      ) async {
        return switch (request.url.path) {
          '/api/v1/auth/login' => tokenResponse(initialTokens),
          '/api/v1/users/me' => jsonResponse(200, testUser),
          _ => throw StateError('Unexpected request ${request.url}'),
        };
      });
      await first.restore();
      await first.signIn('roma@example.com', 'test-password');
      first.dispose();
      final entries = await storage.readAll();
      expect(entries, hasLength(1));
      expect(jsonDecode(entries.values.single), initialTokens.toJson());

      final restored = testSession(store: const SecureTokenStore(), (
        request,
      ) async {
        expect(request.url.path, '/api/v1/users/me');
        expect(request.headers['authorization'], 'Bearer first-access');
        return jsonResponse(200, testUser);
      });
      addTearDown(restored.dispose);
      await restored.restore();
      expect(restored.phase, SessionPhase.signedIn);
      expect(restored.user!.name, 'Рома');
    },
  );

  test(
    'Wrong password leaves the session signed out with empty storage',
    () async {
      final store = MemoryTokenStore();
      final session = testSession(store: store, (request) async {
        expect(request.url.path, '/api/v1/auth/login');
        return errorResponse(401, 'INVALID_CREDENTIALS');
      });
      addTearDown(session.dispose);
      await session.restore();
      await expectLater(
        session.signIn('roma@example.com', 'wrong-password'),
        throwsA(
          isA<AuthFailure>().having(
            (e) => e.code,
            'code',
            'INVALID_CREDENTIALS',
          ),
        ),
      );
      expect(session.phase, SessionPhase.signedOut);
      expect(store.tokens, isNull);
      expect(store.writes, 0);
    },
  );

  test('Concurrent and delayed 401 responses share a rotation and replay unchanged', () async {
    final store = MemoryTokenStore(initialTokens);
    final firstTwoSent = Completer<void>();
    final refreshStarted = Completer<void>();
    final finishRotation = Completer<void>();
    final lateSent = Completer<void>();
    final releaseLate = Completer<void>();
    final attempts = <http.Request>[];
    var refreshes = 0;
    var rejected = 0;

    final session = testSession(store: store, (request) async {
      switch (request.url.path) {
        case '/api/v1/users/me':
          return jsonResponse(200, testUser);
        case '/api/v1/auth/refresh':
          expect(request.headers['authorization'], isNull);
          expect(jsonDecode(request.body), {
            'refresh_token': initialTokens.refreshToken,
          });
          refreshes++;
          refreshStarted.complete();
          await finishRotation.future;
          return tokenResponse(rotatedTokens);
        case '/api/v1/trips':
          attempts.add(request);
          if (request.headers['authorization'] == 'Bearer first-access') {
            if (request.url.query == 'late=1') {
              lateSent.complete();
              await releaseLate.future;
            } else {
              if (++rejected == 2) firstTwoSent.complete();
              await firstTwoSent.future;
            }
            return errorResponse(401, 'INVALID_ACCESS_TOKEN');
          }
          expect(request.headers['authorization'], 'Bearer new-access');
          return jsonResponse(200, {});
        default:
          throw StateError('Unexpected request ${request.url}');
      }
    });
    addTearDown(session.dispose);
    await session.restore();

    final trips = testBaseUri.resolve('api/v1/trips');
    const key = 'afe8a265-77a4-4b8b-b9f2-1d3b502a873f';
    final bytes = Uint8List.fromList([0, 240, 12, 42, 255]);
    final write = session.client.post(
      trips,
      headers: {
        'Idempotency-Key': key,
        'Content-Type': 'application/octet-stream',
      },
      body: bytes,
    );
    final read = session.client.get(trips);
    final late = session.client.get(trips.replace(query: 'late=1'));
    await Future.wait([refreshStarted.future, lateSent.future]);
    finishRotation.complete();
    expect((await write).statusCode, 200);
    expect((await read).statusCode, 200);
    releaseLate.complete();
    expect((await late).statusCode, 200);

    expect(refreshes, 1);
    expect(store.tokens!.toJson(), rotatedTokens.toJson());
    expect(store.writes, 1);
    expect(attempts, hasLength(6));
    final writes = attempts.where((request) => request.method == 'POST');
    expect(writes, hasLength(2));
    for (final attempt in writes) {
      expect(attempt.headers['idempotency-key'], key);
      expect(attempt.bodyBytes, bytes);
      expect(attempt.followRedirects, isFalse);
    }
  });

  test('An unkeyed mutation and a multipart body are each sent once', () async {
    final store = MemoryTokenStore(initialTokens);
    var mutations = 0;
    var rotations = 0;
    final session = testSession(store: store, (request) async {
      switch (request.url.path) {
        case '/api/v1/users/me':
          return jsonResponse(200, testUser);
        case '/api/v1/auth/refresh':
          rotations++;
          return tokenResponse(rotatedTokens);
        case '/api/v1/trips':
          mutations++;
          return errorResponse(401, 'INVALID_ACCESS_TOKEN');
        default:
          throw StateError('Unexpected request ${request.url}');
      }
    });
    addTearDown(session.dispose);
    await session.restore();
    final trips = testBaseUri.resolve('api/v1/trips');
    expect((await session.client.post(trips, body: 'create')).statusCode, 401);
    final multipart = http.MultipartRequest('POST', trips)
      ..headers['Idempotency-Key'] = 'afe8a265-77a4-4b8b-b9f2-1d3b502a873f'
      ..fields['name'] = 'Trip';
    final response = await session.client.send(multipart);
    expect(response.statusCode, 401);
    await response.stream.drain<void>();
    expect(mutations, 2);
    expect(rotations, 2);
  });

  test(
    'Other origins and same-origin non-API paths never receive the token',
    () async {
      final session = testSession(store: MemoryTokenStore(initialTokens), (
        request,
      ) async {
        if (request.url == testBaseUri.resolve('api/v1/users/me')) {
          return jsonResponse(200, testUser);
        }
        expect(request.headers['authorization'], isNull);
        return jsonResponse(200, {});
      });
      addTearDown(session.dispose);
      await session.restore();
      await session.client.get(
        Uri.parse('https://other.example.test/api/v1/trips'),
      );
      await session.client.get(
        testBaseUri.replace(port: 444, path: '/api/v1/trips'),
      );
      await session.client.get(testBaseUri.resolve('outside/api/v1/trips'));
    },
  );

  test('An unreachable refresh preserves storage and can be retried', () async {
    final store = MemoryTokenStore(initialTokens);
    var online = false;
    final session = testSession(store: store, (request) async {
      switch (request.url.path) {
        case '/api/v1/users/me':
          return request.headers['authorization'] == 'Bearer new-access'
              ? jsonResponse(200, testUser)
              : errorResponse(401, 'INVALID_ACCESS_TOKEN');
        case '/api/v1/auth/refresh':
          if (!online) throw http.ClientException('No internet', request.url);
          return tokenResponse(rotatedTokens);
        default:
          throw StateError('Unexpected request ${request.url}');
      }
    });
    addTearDown(session.dispose);
    await session.restore();
    expect(session.phase, SessionPhase.unavailable);
    expect(session.failure?.code, 'NETWORK');
    expect(store.tokens, initialTokens);
    expect(store.clears, 0);

    online = true;
    await session.retryProfile();
    expect(session.phase, SessionPhase.signedIn);
    expect(store.tokens!.toJson(), rotatedTokens.toJson());
  });

  test('Retry saves the rotated pair and a new session restores it', () async {
    FlutterSecureStorage.setMockInitialValues({});
    const store = SecureTokenStore();
    await store.write(initialTokens);
    final failingStore = _FailOnceTokenStore();
    var refreshes = 0;
    final session = testSession(store: failingStore, (request) async {
      switch (request.url.path) {
        case '/api/v1/users/me':
          final authorization = request.headers['authorization'];
          if (authorization == 'Bearer first-access') {
            return errorResponse(401, 'INVALID_ACCESS_TOKEN');
          }
          expect(authorization, 'Bearer new-access');
          return jsonResponse(200, testUser);
        case '/api/v1/auth/refresh':
          refreshes++;
          expect(jsonDecode(request.body), {
            'refresh_token': initialTokens.refreshToken,
          });
          return tokenResponse(rotatedTokens);
        default:
          throw StateError('Unexpected request ${request.url}');
      }
    });

    await session.restore();
    expect(session.phase, SessionPhase.unavailable);
    expect(session.failure?.code, 'SESSION_STORAGE');
    expect((await store.read())?.toJson(), initialTokens.toJson());

    await session.retryProfile();
    expect(session.phase, SessionPhase.signedIn);
    session.dispose();

    expect(refreshes, 1);
    expect(failingStore.writeAttempts, [
      rotatedTokens.toJson(),
      rotatedTokens.toJson(),
    ]);
    final entries = await const FlutterSecureStorage().readAll();
    expect(entries, hasLength(1));
    expect(jsonDecode(entries.values.single), rotatedTokens.toJson());

    final restarted = testSession(store: const SecureTokenStore(), (
      request,
    ) async {
      expect(request.url.path, '/api/v1/users/me');
      expect(request.headers['authorization'], 'Bearer new-access');
      return jsonResponse(200, testUser);
    });
    addTearDown(restarted.dispose);
    await restarted.restore();
    expect(restarted.phase, SessionPhase.signedIn);
    expect(restarted.user?.name, 'Рома');
  });

  test(
    'Retrying GET /trips saves the rotated pair across app restart',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      const store = SecureTokenStore();
      await store.write(initialTokens);
      final failingStore = _FailOnceTokenStore();
      final tripTokens = <String?>[];
      var refreshes = 0;
      final session = testSession(store: failingStore, (request) async {
        switch (request.url.path) {
          case '/api/v1/users/me':
            return jsonResponse(200, testUser);
          case '/api/v1/trips':
            expect(request.method, 'GET');
            final authorization = request.headers['authorization'];
            tripTokens.add(authorization);
            return authorization == 'Bearer first-access'
                ? errorResponse(401, 'INVALID_ACCESS_TOKEN')
                : jsonResponse(200, {'items': []});
          case '/api/v1/auth/refresh':
            refreshes++;
            expect(jsonDecode(request.body), {
              'refresh_token': initialTokens.refreshToken,
            });
            return tokenResponse(rotatedTokens);
          default:
            throw StateError('Unexpected request ${request.url}');
        }
      });
      await session.restore();
      expect(session.phase, SessionPhase.signedIn);
      final trips = testBaseUri.resolve('api/v1/trips');

      await expectLater(
        session.client.get(trips),
        throwsA(
          isA<AuthFailure>().having((e) => e.code, 'code', 'SESSION_STORAGE'),
        ),
      );
      expect((await store.read())?.toJson(), initialTokens.toJson());
      expect((await session.client.get(trips)).statusCode, 200);
      expect(tripTokens, ['Bearer first-access', 'Bearer new-access']);
      expect((await store.read())?.toJson(), rotatedTokens.toJson());
      session.dispose();

      final restarted = testSession(store: const SecureTokenStore(), (
        request,
      ) async {
        expect(request.url.path, '/api/v1/users/me');
        expect(request.headers['authorization'], 'Bearer new-access');
        return jsonResponse(200, testUser);
      });
      addTearDown(restarted.dispose);
      await restarted.restore();
      expect(restarted.phase, SessionPhase.signedIn);
      expect(restarted.user?.name, 'Рома');
      expect(refreshes, 1);
    },
  );

  test(
    'Logout cancels the trips request waiting to persist rotated tokens',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      const store = SecureTokenStore();
      await store.write(initialTokens);
      final retryWriteStarted = Completer<void>();
      final finishRetryWrite = Completer<void>();
      final failingStore = _FailOnceTokenStore(
        beforeRetry: () async {
          retryWriteStarted.complete();
          await finishRetryWrite.future;
        },
      );
      final tripTokens = <String?>[];
      final session = testSession(store: failingStore, (request) async {
        switch (request.url.path) {
          case '/api/v1/users/me':
            return jsonResponse(200, testUser);
          case '/api/v1/trips':
            tripTokens.add(request.headers['authorization']);
            return errorResponse(401, 'INVALID_ACCESS_TOKEN');
          case '/api/v1/auth/refresh':
            return tokenResponse(rotatedTokens);
          case '/api/v1/auth/logout':
            expect(jsonDecode(request.body), {
              'refresh_token': rotatedTokens.refreshToken,
            });
            return noContent();
          default:
            throw StateError('Unexpected request ${request.url}');
        }
      });
      addTearDown(session.dispose);
      await session.restore();
      expect(session.phase, SessionPhase.signedIn);
      final trips = testBaseUri.resolve('api/v1/trips');
      await expectLater(session.client.get(trips), throwsA(isA<AuthFailure>()));

      final retry = expectLater(
        session.client.get(trips),
        throwsA(isA<http.ClientException>()),
      );
      await Future.any([retryWriteStarted.future, retry]);
      expect(retryWriteStarted.isCompleted, isTrue);
      final logout = session.signOut();
      finishRetryWrite.complete();
      await Future.wait([retry, logout]);

      expect(tripTokens, ['Bearer first-access']);
      expect(session.phase, SessionPhase.signedOut);
      expect(session.user, isNull);
      expect(await store.read(), isNull);
    },
  );

  test('Rejected refresh clears the stored session', () async {
    final store = MemoryTokenStore(initialTokens);
    final session = testSession(store: store, (request) async {
      return switch (request.url.path) {
        '/api/v1/users/me' => errorResponse(401, 'INVALID_ACCESS_TOKEN'),
        '/api/v1/auth/refresh' => errorResponse(401, 'INVALID_REFRESH_TOKEN'),
        _ => throw StateError('Unexpected request ${request.url}'),
      };
    });
    addTearDown(session.dispose);
    await session.restore();
    expect(session.phase, SessionPhase.signedOut);
    expect(store.tokens, isNull);
    expect(store.clears, 1);
  });

  test(
    'Logout clears local storage offline and a new session stays signed out',
    () async {
      final store = MemoryTokenStore(initialTokens);
      final session = testSession(store: store, (request) async {
        switch (request.url.path) {
          case '/api/v1/users/me':
            return jsonResponse(200, testUser);
          case '/api/v1/auth/logout':
            expect(jsonDecode(request.body), {
              'refresh_token': initialTokens.refreshToken,
            });
            throw http.ClientException('No internet', request.url);
          default:
            throw StateError('Unexpected request ${request.url}');
        }
      });
      await session.restore();
      await session.signOut();
      expect(session.phase, SessionPhase.signedOut);
      expect(store.tokens, isNull);
      session.dispose();
      final restored = testSession(
        store: store,
        (request) => throw StateError('Unexpected request'),
      );
      addTearDown(restored.dispose);
      await restored.restore();
      expect(restored.phase, SessionPhase.signedOut);
    },
  );

  for (final whileWriting in [false, true]) {
    test(
      'Logout during refresh (writing=$whileWriting) revokes the token',
      () async {
        final store = _PausedTokenStore(initialTokens);
        final refreshStarted = Completer<void>();
        final finishRotation = Completer<void>();
        String? revoked;
        var tripsRequests = 0;
        final session = testSession(store: store, (request) async {
          switch (request.url.path) {
            case '/api/v1/users/me':
              return jsonResponse(200, testUser);
            case '/api/v1/trips':
              tripsRequests++;
              return errorResponse(401, 'INVALID_ACCESS_TOKEN');
            case '/api/v1/auth/refresh':
              refreshStarted.complete();
              await finishRotation.future;
              return tokenResponse(rotatedTokens);
            case '/api/v1/auth/logout':
              revoked =
                  (jsonDecode(request.body) as Map)['refresh_token'] as String;
              return noContent();
            default:
              throw StateError('Unexpected request ${request.url}');
          }
        });
        addTearDown(session.dispose);
        await session.restore();
        final request = session.client.get(testBaseUri.resolve('api/v1/trips'));
        await refreshStarted.future;
        if (whileWriting) {
          finishRotation.complete();
          await store.writeStarted.future;
        }
        final logout = session.signOut();
        if (!whileWriting) finishRotation.complete();
        store.finishWrite.complete();

        await logout;
        expect((await request).statusCode, 401);
        expect(tripsRequests, 1);
        expect(revoked, rotatedTokens.refreshToken);
        expect(session.phase, SessionPhase.signedOut);
        expect(session.user, isNull);
        expect(store.tokens, isNull);
        expect(store.writes, whileWriting ? 1 : 0);
        expect(store.clears, 1);
      },
    );
  }
}

class _FailOnceTokenStore extends SecureTokenStore {
  _FailOnceTokenStore({this.beforeRetry});

  final Future<void> Function()? beforeRetry;
  final writeAttempts = <Map<String, String>>[];

  @override
  Future<void> write(AuthTokens tokens) async {
    writeAttempts.add(tokens.toJson());
    if (writeAttempts.length == 1) throw const AuthFailure('SESSION_STORAGE');
    await beforeRetry?.call();
    await super.write(tokens);
  }
}

class _PausedTokenStore extends MemoryTokenStore {
  _PausedTokenStore(super.tokens);

  final writeStarted = Completer<void>();
  final finishWrite = Completer<void>();

  @override
  Future<void> write(AuthTokens value) async {
    writeStarted.complete();
    await finishWrite.future;
    await super.write(value);
  }
}
