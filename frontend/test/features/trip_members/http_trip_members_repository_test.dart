import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:t_travels/features/trip_members/application/trip_members_controller.dart';
import 'package:t_travels/features/trip_members/application/trip_membership_actions.dart';
import 'package:t_travels/features/trip_members/data/http_trip_members_repository.dart';
import 'package:t_travels/features/trip_members/domain/trip_member.dart';
import 'package:t_travels/features/trip_members/domain/trip_members_repository.dart';

final _baseUri = Uri.parse('https://example.test/gateway/');
const _tripPath = '/gateway/api/v1/trips/trip';
const _avatarPath = '/api/v1/users/member/avatar';

void main() {
  test('reads names, roles and avatars across a single revision', () async {
    final queries = <Map<String, String>>[];
    final repository = HttpTripMembersRepository(
      MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '$_tripPath/members');
        queries.add(request.url.queryParameters);
        return queries.length == 1
            ? _page(List.generate(100, (index) => _member('id-$index')), '17')
            : _page([
                _member(
                  'member',
                  name: 'Алёна Морозова',
                  role: 'owner',
                  avatar: _avatarPath,
                ),
              ], '17');
      }),
      _baseUri,
      'trip',
    );

    final members = await repository.listMembers();

    expect(members, hasLength(101));
    expect(members.first.role, TripMemberRole.member);
    expect(members.first.avatarPath, isNull);
    expect(members.last.name, 'Алёна Морозова');
    expect(members.last.role, TripMemberRole.owner);
    expect(members.last.avatarPath, _avatarPath);
    expect(queries, [
      {'limit': '100', 'offset': '0'},
      {'limit': '100', 'offset': '100', 'revision': '17'},
    ]);
  });

  for (final mismatch in [false, true]) {
    test(
      'restarts from the first page after a revision conflict ($mismatch)',
      () async {
        final queries = <Map<String, String>>[];
        final repository = HttpTripMembersRepository(
          MockClient((request) async {
            queries.add(request.url.queryParameters);
            return switch (queries.length) {
              1 => _page(
                List.generate(100, (index) => _member('old-$index')),
                '17',
              ),
              2 when mismatch => _page([_member('stale')], '18'),
              2 => _failure('SNAPSHOT_REVISION_CONFLICT', 409),
              _ => _page([_member('fresh')], '18'),
            };
          }),
          _baseUri,
          'trip',
        );

        final members = await repository.listMembers();

        expect(members.map((member) => member.userId), ['fresh']);
        expect(queries, [
          {'limit': '100', 'offset': '0'},
          {'limit': '100', 'offset': '100', 'revision': '17'},
          {'limit': '100', 'offset': '0'},
        ]);
      },
    );
  }

  test('fetches the avatar through the supplied API client', () async {
    var requests = 0;
    final repository = HttpTripMembersRepository(
      MockClient((request) async {
        requests++;
        expect(request.method, 'GET');
        expect(
          request.url.toString(),
          'https://example.test/gateway$_avatarPath',
        );
        expect(request.followRedirects, isFalse);
        return http.Response.bytes([1, 2, 3], 200);
      }),
      _baseUri,
      'trip',
    );

    expect(await repository.getAvatar(_avatar(_avatarPath)), [1, 2, 3]);
    expect(
      await repository.getAvatar(_avatar('//external.test$_avatarPath')),
      isNull,
    );
    expect(await repository.getAvatar(_avatar(null)), isNull);
    expect(requests, 1);
  });

  test('refreshes the roster after a successful exclusion', () async {
    final requests = <String>[];
    final controller = TripMembersController(
      HttpTripMembersRepository(
        MockClient((request) async {
          requests.add(request.method);
          if (request.method == 'DELETE') {
            expect(request.url.path, '$_tripPath/members/member');
            expect(
              request.headers['idempotency-key'],
              matches(r'^[0-9a-f-]{36}$'),
            );
            return http.Response('', 204);
          }
          return requests.length == 1
              ? _page([_member('owner'), _member('member')], '17')
              : _page([_member('owner'), _member('new-member')], '18');
        }),
        _baseUri,
        'trip',
      ),
    );
    addTearDown(controller.dispose);

    await controller.refresh();
    await controller.removeMember('member');

    expect(requests, ['GET', 'DELETE', 'GET']);
    expect(controller.members?.map((member) => member.userId), [
      'owner',
      'new-member',
    ]);
  });

  test(
    'retains the remaining members when exclusion succeeds but refresh fails',
    () async {
      var count = 0;
      final controller = TripMembersController(
        HttpTripMembersRepository(
          MockClient(
            (request) async => switch (++count) {
              1 => _page([_member('owner'), _member('member')], '17'),
              2 => http.Response('', 204),
              _ => http.Response('', 503),
            },
          ),
          _baseUri,
          'trip',
        ),
      );
      addTearDown(controller.dispose);

      await controller.refresh();
      await controller.removeMember('member');

      expect(controller.members?.map((member) => member.userId), ['owner']);
      expect(controller.loadFailed, isTrue);
      expect(controller.changingMembership, isFalse);
    },
  );

  test('leave posts without a body and accepts 204', () async {
    final repository = HttpTripMembersRepository(
      MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '$_tripPath/leave');
        expect(request.headers['idempotency-key'], 'leave-key');
        expect(request.bodyBytes, isEmpty);
        return http.Response('', 204);
      }),
      _baseUri,
      'trip',
    );

    await repository.leave(idempotencyKey: 'leave-key');
  });

  for (final code in [
    'NONZERO_MEMBER_BALANCE',
    'MEMBER_DISPUTE_OPEN',
    'TRIP_OWNER_REQUIRED',
  ]) {
    test('preserves the server refusal $code for both operations', () async {
      final repository = HttpTripMembersRepository(
        MockClient((request) async {
          expect(request.bodyBytes, isEmpty);
          expect(request.headers['idempotency-key'], 'test-key');
          expect(request.url.path, switch (request.method) {
            'DELETE' => '$_tripPath/members/member',
            'POST' => '$_tripPath/leave',
            _ => fail('Unexpected HTTP method'),
          });
          return _failure(code, 409);
        }),
        _baseUri,
        'trip',
      );
      final refusal = isA<TripMembersRequestFailure>()
          .having((error) => error.statusCode, 'status', 409)
          .having((error) => error.code, 'code', code);

      await expectLater(
        repository.leave(idempotencyKey: 'test-key'),
        throwsA(refusal),
      );
      await expectLater(
        repository.removeMember('member', idempotencyKey: 'test-key'),
        throwsA(refusal),
      );
    });
  }

  test(
    'reuses the key after an uncertain result and renews it after a refusal',
    () async {
      final keys = <String>[];
      final actions = TripMembershipActions(
        HttpTripMembersRepository(
          MockClient((request) async {
            keys.add(request.headers['idempotency-key']!);
            return switch (keys.length) {
              1 => http.Response('', 502),
              2 => _failure('NONZERO_MEMBER_BALANCE', 409),
              _ => http.Response('', 204),
            };
          }),
          _baseUri,
          'trip',
        ),
      );

      await expectLater(
        actions.leave(),
        throwsA(isA<TripMembersRequestFailure>()),
      );
      await expectLater(
        actions.leave(),
        throwsA(isA<TripMembersRequestFailure>()),
      );
      await actions.leave();

      expect(keys[0], matches(r'^[0-9a-f-]{36}$'));
      expect(keys[1], keys[0]);
      expect(keys[2], isNot(keys[0]));
    },
  );
}

TripMember _avatar(String? path) => TripMember(
  userId: 'member',
  name: 'Имя',
  role: TripMemberRole.member,
  avatarPath: path,
);

Map<String, Object> _member(
  String id, {
  String name = 'Участник',
  String role = 'member',
  String? avatar,
}) => {'user_id': id, 'name': name, 'role': role, 'avatar_url': ?avatar};

http.Response _page(List<Object?> items, String revision) => http.Response(
  jsonEncode(items),
  200,
  headers: {
    'content-type': 'application/json; charset=utf-8',
    'x-snapshot-revision': revision,
  },
);

http.Response _failure(String code, int status) => http.Response(
  jsonEncode({
    'error': {'code': code},
  }),
  status,
);
