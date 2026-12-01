import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:t_travels/features/auth/domain/auth_models.dart';
import 'package:t_travels/features/disputes/data/http_disputes_repository.dart';
import 'package:t_travels/features/disputes/domain/dispute_attempt.dart';
import 'package:t_travels/features/disputes/domain/disputes_repository.dart';

import '../../auth_test_support.dart';

const _tripId = 'c0af9845-e129-4047-8cb3-77ea14d3135f';
const _expenseId = '410782e1-811e-4612-8430-c886bed906e7';
const _authorId = 'd39239ca-439a-4f60-af05-b3eee9373767';
const _otherId = 'c4e7e1c0-f2d3-4f29-b711-9525abe1193b';
const _disputeId = '03e14c36-9336-47f0-b113-bc2f3651f916';
const _expensePath = '/api/v1/trips/$_tripId/expenses/$_expenseId';
const _reason = 'Я не участвовал в обеде';
const _openDispute = {
  'id': _disputeId,
  'expense_id': _expenseId,
  'created_by': _authorId,
  'reason': _reason,
  'created_at': '2026-12-01T10:00:00Z',
  'resolved_at': null,
};
final _closedDispute = {..._openDispute, 'resolved_at': '2026-12-01T10:10:00Z'};

void main() {
  test('validates the trimmed reason using Unicode code points', () {
    expect(OpenDisputeAttempt(' $_reason ').reason, _reason);
    expect(OpenDisputeAttempt('🍲' * 1000).reason.runes.length, 1000);
    for (final invalid in ['', '  ', '🍲' * 1001, 'обед\u0000']) {
      expect(() => OpenDisputeAttempt(invalid), throwsArgumentError);
    }
  });

  test(
    'opens and resolves using the signed-in accounts and rereads the expense',
    () async {
      const otherTokens = AuthTokens(
        accessToken: 'other-access',
        refreshToken: 'other-refresh',
      );
      var isOpen = false;
      final expenseReads = <String>[];
      final postKeys = <String>[];
      Future<http.Response> handle(http.Request request) async {
        final token = request.headers['authorization'];
        final String accountId;
        if (token == 'Bearer ${initialTokens.accessToken}') {
          accountId = _authorId;
        } else if (token == 'Bearer ${otherTokens.accessToken}') {
          accountId = _otherId;
        } else {
          fail('Unexpected authorization header');
        }
        switch ((request.method, request.url.path)) {
          case ('GET', '/api/v1/users/me'):
            return jsonResponse(200, {...testUser, 'id': accountId});
          case ('GET', _expensePath):
            expenseReads.add(accountId);
            return _expenseResponse(isOpen ? _openDispute : null);
          case ('POST', '$_expensePath/dispute'):
            expect(accountId, _authorId);
            postKeys.add(request.headers['idempotency-key']!);
            expect(jsonDecode(request.body), {'reason': _reason});
            isOpen = true;
            return jsonResponse(201, _openDispute);
          case ('POST', '$_expensePath/dispute/resolve'):
            postKeys.add(request.headers['idempotency-key']!);
            expect(jsonDecode(request.body), {'dispute_id': _disputeId});
            if (accountId != _authorId) {
              return errorResponse(403, 'DISPUTE_AUTHOR_REQUIRED');
            }
            isOpen = false;
            return jsonResponse(200, _closedDispute);
          default:
            fail('Unexpected request: ${request.method} ${request.url}');
        }
      }

      final author = testSession(
        handle,
        store: MemoryTokenStore(initialTokens),
      );
      final other = testSession(handle, store: MemoryTokenStore(otherTokens));
      addTearDown(author.dispose);
      addTearDown(other.dispose);
      await author.restore();
      await other.restore();
      expect(author.user?.id, _authorId);
      expect(other.user?.id, _otherId);

      final authorRepository = _repository(author.client);
      final otherRepository = _repository(other.client);
      final open = OpenDisputeAttempt(_reason);
      final expense = await authorRepository.open(open);
      final current = expense.dispute!;
      expect(expense.amountKopecks, 160000);
      expect(expense.shares, [
        (memberId: _authorId, amountKopecks: 70000, basisPoints: null),
        (memberId: _otherId, amountKopecks: 90000, basisPoints: null),
      ]);
      expect(current.id, _disputeId);
      expect(current.authorId, _authorId);
      expect(current.reason, _reason);
      expect(current.isOpen, isTrue);
      expect(current.canResolve(_authorId), isTrue);
      expect(current.canResolve(_otherId), isFalse);

      final rejected = ResolveDisputeAttempt(disputeId: current.id);
      await expectLater(
        otherRepository.resolve(rejected),
        throwsA(
          isA<DisputeFailure>()
              .having(
                (error) => error.kind,
                'kind',
                DisputeFailureKind.authorRequired,
              )
              .having((error) => error.statusCode, 'status', 403),
        ),
      );
      expect((await otherRepository.load()).dispute?.id, current.id);

      final resolve = ResolveDisputeAttempt(disputeId: current.id);
      final closed = (await authorRepository.resolve(resolve)).dispute!;
      expect(closed.id, current.id);
      expect(closed.isOpen, isFalse);
      expect(closed.canResolve(_authorId), isFalse);
      expect(closed.resolvedAt, DateTime.utc(2026, 12, 1, 10, 10));
      expect(expenseReads, [_authorId, _otherId, _authorId]);
      expect(postKeys, [
        open.idempotencyKey,
        rejected.idempotencyKey,
        resolve.idempotencyKey,
      ]);
      expect(postKeys.toSet(), hasLength(3));
    },
  );

  test(
    'preserves the key and exact body when either action is retried',
    () async {
      final requests = <({String path, String key, List<int> body})>[];
      final counts = <String, int>{};
      final repository = _mockRepository((request) async {
        if (request.method == 'GET') return _expenseResponse();
        final path = request.url.path;
        requests.add((
          path: path,
          key: request.headers['idempotency-key']!,
          body: request.bodyBytes,
        ));
        if (counts.update(path, (count) => count + 1, ifAbsent: () => 1) == 1) {
          throw http.ClientException('Connection interrupted', request.url);
        }
        return path.endsWith('/resolve')
            ? jsonResponse(200, _closedDispute)
            : jsonResponse(201, _openDispute);
      });

      final open = OpenDisputeAttempt(_reason);
      await expectLater(
        repository.open(open),
        throwsA(isA<http.ClientException>()),
      );
      await repository.open(open);

      final resolve = ResolveDisputeAttempt(disputeId: _disputeId);
      await expectLater(
        repository.resolve(resolve),
        throwsA(isA<http.ClientException>()),
      );
      await repository.resolve(resolve);

      expect(requests, hasLength(4));
      for (final index in [0, 2]) {
        expect(requests[index + 1].path, requests[index].path);
        expect(requests[index + 1].key, requests[index].key);
        expect(requests[index + 1].body, requests[index].body);
      }
      expect(requests[0].key, isNot(requests[2].key));
    },
  );

  test(
    'on an open conflict uses the dispute returned by the expense',
    () async {
      final repository = _mockRepository((request) async {
        return switch ((request.method, request.url.path)) {
          ('POST', '$_expensePath/dispute') => errorResponse(
            409,
            'EXPENSE_DISPUTE_OPEN',
          ),
          ('GET', _expensePath) => _expenseResponse({
            ..._openDispute,
            'created_by': _otherId,
          }),
          _ => fail('Unexpected request: ${request.method} ${request.url}'),
        };
      });
      final current = (await repository.open(
        OpenDisputeAttempt('Другая причина'),
      )).dispute;
      expect(current?.authorId, _otherId);
      expect(current?.reason, _reason);
    },
  );

  for (final status in [201, 409]) {
    test(
      'only rereads the expense after an open response of $status',
      () async {
        final posts = <({String? key, String body})>[];
        var expenseReads = 0;
        final repository = _mockRepository((request) async {
          switch ((request.method, request.url.path)) {
            case ('POST', '$_expensePath/dispute'):
              posts.add((
                key: request.headers['idempotency-key'],
                body: request.body,
              ));
              return status == 201
                  ? jsonResponse(201, _openDispute)
                  : errorResponse(409, 'EXPENSE_DISPUTE_OPEN');
            case ('GET', _expensePath):
              if (++expenseReads == 1) {
                throw http.ClientException(
                  'Connection interrupted',
                  request.url,
                );
              }
              return _expenseResponse();
            default:
              fail('Unexpected request: ${request.method} ${request.url}');
          }
        });

        final attempt = OpenDisputeAttempt(_reason);
        await expectLater(
          repository.open(attempt),
          throwsA(isA<DisputeRefreshFailed>()),
        );
        expect((await repository.open(attempt)).dispute, isNull);
        expect(posts, [
          (key: attempt.idempotencyKey, body: jsonEncode({'reason': _reason})),
        ]);
        expect(expenseReads, 2);
      },
    );
  }

  test('on concurrent resolution uses the current expense, including a newer dispute', () async {
    const replacementId = '9c2583da-cf27-49a2-aaa6-f9149a5c4aa4';
    var replacementOpen = false;
    var replayConfirmed = false;
    final repository = _mockRepository((request) async {
      return switch ((request.method, request.url.path)) {
        ('POST', '$_expensePath/dispute/resolve') when replayConfirmed =>
          jsonResponse(200, _closedDispute),
        ('POST', '$_expensePath/dispute/resolve') => errorResponse(
          404,
          'DISPUTE_NOT_FOUND',
        ),
        ('GET', _expensePath) => _expenseResponse(
          replacementOpen ? {..._openDispute, 'id': replacementId} : null,
        ),
        _ => fail('Unexpected request: ${request.method} ${request.url}'),
      };
    });
    final attempt = ResolveDisputeAttempt(disputeId: _disputeId);
    expect((await repository.resolve(attempt)).dispute, isNull);
    replacementOpen = true;
    expect((await repository.resolve(attempt)).dispute?.id, replacementId);
    replayConfirmed = true;
    final nextAttempt = ResolveDisputeAttempt(disputeId: _disputeId);
    expect((await repository.resolve(nextAttempt)).dispute?.id, replacementId);
  });

  test(
    'does not interpret other conflicts as an already-open dispute',
    () async {
      final repository = _mockRepository((request) async {
        expect(request.method, 'POST');
        return errorResponse(409, 'IDEMPOTENCY_KEY_REUSED');
      });
      await expectLater(
        repository.open(OpenDisputeAttempt(_reason)),
        throwsA(
          isA<DisputeFailure>().having(
            (error) => error.kind,
            'kind',
            DisputeFailureKind.requestFailed,
          ),
        ),
      );
    },
  );
}

http.Response _expenseResponse([Map<String, Object?>? dispute]) =>
    jsonResponse(200, {
      'title': 'Обед',
      'amount': 160000,
      'participants': [
        {'user_id': _authorId, 'amount': 70000},
        {'user_id': _otherId, 'amount': 90000},
      ],
      'dispute': ?dispute,
    });

HttpDisputesRepository _mockRepository(MockClientHandler handler) {
  final client = MockClient(handler);
  addTearDown(client.close);
  return _repository(client);
}

HttpDisputesRepository _repository(http.Client client) =>
    HttpDisputesRepository(
      client,
      testBaseUri,
      tripId: _tripId,
      expenseId: _expenseId,
    );
