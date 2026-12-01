import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:t_travels/app/main_tab.dart';
import 'package:t_travels/app/travel_app.dart';

import '../../auth_test_support.dart';

const _tripId = '68bed285-c329-4da0-b4a9-6c5990018ac9';
const _otherId = 'aa86b235-3188-4b2c-9262-532a979ed4b1';
const _tripList = '/api/v1/trips';
const _tripPath = '$_tripList/$_tripId';
const _otherPath = '$_tripList/$_otherId';
const _owner = 'c1986484-1181-464f-ac93-a982c996877e';

void main() {
  for (final blocked in [false, true]) {
    testWidgets('departure from the trip card (balance conflict: $blocked)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var departed = false;
      var departures = 0;
      final session = testSession((request) async {
        expect(request.headers['authorization'], 'Bearer first-access');
        switch ((request.method, request.url.path)) {
          case ('GET', '/api/v1/users/me'):
            return jsonResponse(200, testUser);
          case ('GET', '/api/v1/notifications'):
            return jsonResponse(200, []);
          case ('GET', _tripList):
            return jsonResponse(200, [
              if (!departed) _trip(_tripId, 'Выходные в Казани'),
              _trip(_otherId, 'Поездка в Тверь'),
            ]);
          case ('GET', _tripPath):
            return jsonResponse(200, _trip(_tripId, 'Выходные в Казани'));
          case ('GET', '$_tripPath/budget'):
            return jsonResponse(200, {
              'budget': 300000,
              'spent': 0,
              'remaining': 300000,
              'currency': 'RUB',
            });
          case ('GET', '$_tripPath/members'):
            return _snapshot([
              {'user_id': _owner, 'name': 'Анна Орлова', 'role': 'owner'},
              {
                'user_id': testUser['id'],
                'name': testUser['name'],
                'role': 'member',
              },
            ]);
          case ('GET', '$_tripPath/balances'):
            return _snapshot([
              {
                'user_id': _owner,
                'name': 'Анна Орлова',
                'balance': blocked ? 80000 : 0,
              },
              {
                'user_id': testUser['id'],
                'name': testUser['name'],
                'balance': blocked ? -80000 : 0,
              },
            ]);
          case ('GET', '$_tripPath/settlements'):
          case ('GET', '$_otherPath/members'):
          case ('GET', '$_otherPath/expenses'):
          case ('GET', '$_otherPath/settlements'):
            return _snapshot([]);
          case ('GET', '$_otherPath/balances'):
            return _snapshot([
              {
                'user_id': testUser['id'],
                'name': testUser['name'],
                'balance': 0,
              },
            ]);
          case ('GET', '$_otherPath/settlements/suggestions'):
            return jsonResponse(200, {
              'revision': 1,
              'has_open_disputes': false,
              'optimal': true,
              'transfers': [],
            });
          case ('GET', '$_tripPath/settlements/suggestions'):
            return jsonResponse(200, {
              'revision': 1,
              'has_open_disputes': false,
              'optimal': true,
              'transfers': [
                if (blocked)
                  {
                    'from_user_id': testUser['id'],
                    'to_user_id': _owner,
                    'amount': 80000,
                  },
              ],
            });
          case ('POST', '$_tripPath/leave'):
            departures++;
            expect(
              request.headers['idempotency-key'],
              matches(r'^[0-9a-f-]{36}$'),
            );
            if (blocked) return errorResponse(409, 'NONZERO_MEMBER_BALANCE');
            departed = true;
            return noContent();
          default:
            fail('Unexpected request: ${request.method} ${request.url}');
        }
      }, store: MemoryTokenStore(initialTokens));
      addTearDown(session.dispose);
      await session.restore();
      await tester.pumpWidget(TravelApp(session: session));
      await tester.pumpAndSettle();
      await _tab(tester, MainTab.trips);
      await _tap(tester, find.text('Выходные в Казани'));
      await _tap(tester, find.text('Участники'));
      await _tap(tester, find.text('Выйти из поездки'));
      await _tap(
        tester,
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Выйти из поездки'),
        ),
      );
      expect(departures, 1);

      if (blocked) {
        expect(find.text('У вас ненулевой баланс'), findsOneWidget);
        await _tap(tester, find.text('К взаиморасчётам'));
        expect(find.text('Взаиморасчёты'), findsOneWidget);
        expect(departed, isFalse);
      } else {
        expect(departed, isTrue);
        expect(find.text('Выходные в Казани'), findsNothing);
        expect(find.text('Поездка в Тверь'), findsOneWidget);
        for (final (tab, message) in [
          (MainTab.expenses, 'Пока нет расходов'),
          (MainTab.debts, 'Все рассчитались'),
          (MainTab.history, 'Погашений пока нет'),
        ]) {
          await _tab(tester, tab);
          expect(
            find.descendant(
              of: find.byKey(const Key('trip-selector')),
              matching: find.text('Поездка в Тверь'),
            ),
            findsOneWidget,
          );
          expect(find.text(message), findsOneWidget);
        }
      }
    });
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _tab(WidgetTester tester, MainTab tab) => _tap(
  tester,
  find.descendant(
    of: find.byType(MainNavigation),
    matching: find.text(tab.label),
  ),
);

Map<String, Object> _trip(String id, String name) => {
  'id': id,
  'name': name,
  'destination': 'Россия',
  'start_date': '2027-01-17',
  'end_date': '2027-01-19',
  'budget': 300000,
  'currency': 'RUB',
  'version': 1,
  'role': 'member',
};

http.Response _snapshot(Object items) {
  final response = jsonResponse(200, items);
  response.headers['x-snapshot-revision'] = '1';
  return response;
}
