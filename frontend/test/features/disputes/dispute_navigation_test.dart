import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:t_travels/app/main_tab.dart';
import 'package:t_travels/app/travel_app.dart';

import '../../auth_test_support.dart';

const _tripsPath = '/api/v1/trips';
const _tripId = '68bed285-c329-4da0-b4a9-6c5990018ac9';
const _expenseId = 'eb8a9b48-88ee-4d85-b930-f90190e87280';
const _disputeId = '591785a1-464f-4969-9413-6eb48cfb27ee';
const _tripPath = '$_tripsPath/$_tripId';
const _expensesPath = '$_tripPath/expenses';
const _expensePath = '$_expensesPath/$_expenseId';
const _tripName = 'Северный маршрут';
const _expenseTitle = 'Обед в дороге';
const _reason = 'Нужно сверить сумму';

void main() {
  testWidgets('opens and closes a dispute from the two expense entry points', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final userId = testUser['id']!;
    final trip = {
      'id': _tripId,
      'name': _tripName,
      'destination': 'Сортавала',
      'start_date': '2027-03-01',
      'end_date': '2027-03-04',
      'budget': 100000,
      'currency': 'RUB',
      'version': 1,
      'role': 'owner',
    };
    final expense = {
      'id': _expenseId,
      'trip_id': _tripId,
      'created_by': userId,
      'version': 1,
      'split_type': 'equal',
      'title': _expenseTitle,
      'amount': 10000,
      'date': '2027-03-02',
      'category': 'food',
      'payer_id': userId,
      'participants': [
        {'user_id': userId, 'amount': 10000},
      ],
    };
    final dispute = {
      'id': _disputeId,
      'expense_id': _expenseId,
      'created_by': userId,
      'reason': _reason,
      'created_at': '2027-03-02T10:00:00Z',
      'resolved_at': null,
    };
    var open = false;
    var listReads = 0;
    final keys = <String>[];
    final session = testSession(store: MemoryTokenStore(initialTokens), (
      request,
    ) async {
      expect(request.headers['authorization'], 'Bearer first-access');
      switch ((request.method, request.url.path)) {
        case ('GET', '/api/v1/users/me'):
          return jsonResponse(200, testUser);
        case ('GET', '/api/v1/notifications'):
          return jsonResponse(200, []);
        case ('GET', _tripsPath):
          return jsonResponse(200, [trip]);
        case ('GET', _tripPath):
          return jsonResponse(200, trip);
        case ('GET', '$_tripPath/members'):
          return _page([
            {'user_id': userId, 'name': testUser['name'], 'role': 'owner'},
          ]);
        case ('GET', _expensesPath):
          listReads++;
          return _page([expense]);
        case ('GET', _expensePath):
          return jsonResponse(200, {...expense, if (open) 'dispute': dispute});
        case ('POST', '$_expensePath/dispute'):
          expect(open, isFalse);
          expect(jsonDecode(utf8.decode(request.bodyBytes)), {
            'reason': _reason,
          });
          keys.add(request.headers['idempotency-key']!);
          open = true;
          return jsonResponse(201, dispute);
        case ('POST', '$_expensePath/dispute/resolve'):
          expect(open, isTrue);
          expect(jsonDecode(utf8.decode(request.bodyBytes)), {
            'dispute_id': _disputeId,
          });
          keys.add(request.headers['idempotency-key']!);
          open = false;
          return jsonResponse(200, {
            ...dispute,
            'resolved_at': '2027-03-02T10:01:00Z',
          });
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    });
    addTearDown(session.dispose);
    await session.restore();
    await tester.pumpWidget(TravelApp(session: session));
    await tester.pumpAndSettle();

    await _tapTab(tester, MainTab.expenses);
    await _tap(tester, find.text(_expenseTitle));
    await _tap(tester, find.text('Оспорить расход'));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Причина'),
      _reason,
    );
    await _tap(tester, find.text('Открыть спор'));
    expect(find.text('Расход оспорен'), findsOneWidget);
    await _tap(tester, find.text('К расходу'));
    expect(listReads, 2);
    await _tap(tester, find.text('К расходам'));

    await _tapTab(tester, MainTab.trips);
    await _tap(tester, find.text(_tripName));
    await _tap(tester, find.text('Расходы'));
    await _tap(tester, find.text(_expenseTitle));
    await _tap(tester, find.text('Открытый спор'));
    await _tap(tester, find.text('Принять решение'));
    await _tap(tester, find.text('Закрыть спор'));
    expect(find.text('Спор закрыт'), findsOneWidget);
    expect(open, isFalse);
    expect(keys.toSet(), hasLength(2));
  });
}

http.Response _page(Object body) {
  final response = jsonResponse(200, body);
  return http.Response.bytes(
    response.bodyBytes,
    200,
    headers: {...response.headers, 'x-snapshot-revision': '7'},
  );
}

Future<void> _tapTab(WidgetTester tester, MainTab tab) => _tap(
  tester,
  find.descendant(
    of: find.byType(MainNavigation),
    matching: find.text(tab.label),
  ),
);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}
