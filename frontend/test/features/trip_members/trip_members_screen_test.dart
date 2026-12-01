import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:t_travels/app/api_scope.dart';
import 'package:t_travels/app/app_theme.dart';
import 'package:t_travels/features/trip_members/presentation/open_trip_members.dart';
import 'package:t_travels/features/trip_members/presentation/trip_members_screen.dart';
import 'package:t_travels/features/trips/domain/trip.dart';

import '../../auth_test_support.dart';

const _tripId = '4c42038e-2606-456d-a8d3-e1a92a00f71e';
const _tripPath = '/api/v1/trips/$_tripId';
const _membersPath = '$_tripPath/members';
const _owner = {'user_id': 'owner', 'name': 'Анна Орлова', 'role': 'owner'};
const _member = {'user_id': 'member', 'name': 'Михаил', 'role': 'member'};
final _key = matches(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$');

void main() {
  testWidgets('a member confirms departure and returns a left result', (
    tester,
  ) async {
    var departures = 0;
    TripMembersResult? result;
    await _open(
      tester,
      sessionUser: 'member',
      client: MockClient(
        (request) async => switch ((request.method, request.url.path)) {
          ('GET', _membersPath) => _snapshot([_owner, _member]),
          ('GET', '$_tripPath/balances') => _snapshot([]),
          ('POST', '$_tripPath/leave') => _success(request, () => departures++),
          _ => fail('Unexpected request: ${request.method} ${request.url}'),
        },
      ),
      onResult: (value) => result = value,
    );
    expect(find.text('2 человека · Казань'), findsOneWidget);
    expect(find.text('Михаил (вы)'), findsOneWidget);
    expect(find.text('Организатор'), findsOneWidget);
    expect(find.text('Удалить участника'), findsNothing);

    await _tap(tester, 'Выйти из поездки');
    expect(departures, 0);
    expect(find.text('Выйти из поездки?'), findsOneWidget);
    await _tap(tester, 'Отмена');
    expect(departures, 0);

    await _tap(tester, 'Выйти из поездки');
    await _confirm(tester, 'Выйти из поездки');
    expect(departures, 1);
    expect(result, TripMembersResult.left);
    expect(find.text('Карточка поездки'), findsOneWidget);
  });

  for (final leave in [true, false]) {
    testWidgets('a balance conflict opens settlements (leave: $leave)', (
      tester,
    ) async {
      final action = leave ? 'Выйти из поездки' : 'Удалить участника';
      var writes = 0;
      await _open(
        tester,
        sessionUser: leave ? 'member' : 'owner',
        client: MockClient((request) async {
          switch ((request.method, request.url.path)) {
            case ('GET', _membersPath):
              return _snapshot([_owner, _member]);
            case ('GET', '$_tripPath/balances'):
              return _snapshot([
                {'user_id': 'member', 'name': 'Михаил', 'balance': -80050},
                {'user_id': 'owner', 'name': 'Анна Орлова', 'balance': 80050},
              ]);
            case ('GET', '$_tripPath/settlements'):
              return _snapshot([]);
            case ('GET', '$_tripPath/settlements/suggestions'):
              return jsonResponse(200, {
                'revision': 9,
                'has_open_disputes': false,
                'optimal': true,
                'transfers': [
                  {
                    'from_user_id': 'member',
                    'to_user_id': 'owner',
                    'amount': 80050,
                  },
                ],
              });
            case ('POST', '$_tripPath/leave') when leave:
            case ('DELETE', '$_membersPath/member') when !leave:
              writes++;
              expect(request.headers['idempotency-key'], _key);
              return errorResponse(409, 'NONZERO_MEMBER_BALANCE');
            default:
              fail('Unexpected request: ${request.method} ${request.url}');
          }
        }),
      );
      expect(find.text('−800,50\u00a0₽'), findsOneWidget);
      await _tap(tester, action);
      await _confirm(tester, leave ? action : 'Удалить из поездки');

      expect(writes, 1);
      expect(
        find.text(
          leave ? 'У вас ненулевой баланс' : 'У участника ненулевой баланс',
        ),
        findsOneWidget,
      );
      await _tap(tester, 'К взаиморасчётам');
      expect(find.text('Взаиморасчёты'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text(leave ? 'Михаил (вы)' : 'Михаил'), findsOneWidget);
      expect(find.text(action), findsOneWidget);
    });
  }

  testWidgets('the organizer confirms removal and sees the refreshed list', (
    tester,
  ) async {
    var removed = false;
    var reads = 0;
    await _open(
      tester,
      sessionUser: 'owner',
      client: MockClient((request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', _membersPath):
            reads++;
            return _snapshot([_owner, if (!removed) _member]);
          case ('GET', '$_tripPath/balances'):
            return _snapshot([]);
          case ('DELETE', '$_membersPath/member'):
            return _success(request, () => removed = true);
          default:
            fail('Unexpected request: ${request.method} ${request.url}');
        }
      }),
    );
    expect(find.text('Выйти из поездки'), findsNothing);
    await _tap(tester, 'Удалить участника');
    expect(removed, isFalse);
    await _confirm(tester, 'Удалить из поездки');
    expect(removed, isTrue);
    expect(reads, 2);
    expect(find.text('Михаил'), findsNothing);
    expect(find.text('1 человек · Казань'), findsOneWidget);
  });
}

Future<void> _open(
  WidgetTester tester, {
  required String sessionUser,
  required http.Client client,
  void Function(TripMembersResult?)? onResult,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final trip = Trip(
    id: _tripId,
    details: (
      name: 'Казань',
      destination: 'Казань',
      startDate: DateTime(2026, 12, 21),
      endDate: DateTime(2026, 12, 24),
      budgetKopecks: 0,
    ),
    currency: 'RUB',
    role: sessionUser == 'owner' ? 'owner' : 'member',
    hasCover: false,
  );
  addTearDown(client.close);
  await tester.pumpWidget(
    ApiScope(
      client: client,
      baseUri: testBaseUri,
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () async {
                final result = await openTripMembers(
                  context,
                  trip: trip,
                  currentUserId: sessionUser,
                );
                onResult?.call(result);
              },
              child: const Text('Карточка поездки'),
            ),
          ),
        ),
      ),
    ),
  );
  await _tap(tester, 'Карточка поездки');
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Future<void> _confirm(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(Dialog), matching: find.text(label)),
  );
  await tester.pumpAndSettle();
}

http.Response _snapshot(List<Object> items) => http.Response.bytes(
  utf8.encode(jsonEncode(items)),
  200,
  headers: {'x-snapshot-revision': '17'},
);

http.Response _success(http.Request request, void Function() onMutation) {
  expect(request.headers['idempotency-key'], _key);
  onMutation();
  return noContent();
}
