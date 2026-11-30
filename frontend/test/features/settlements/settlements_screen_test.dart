import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:t_travels/app/app_theme.dart';
import 'package:t_travels/app/travel_app.dart';
import 'package:t_travels/features/settlements/data/http_settlements_repository.dart';
import 'package:t_travels/features/settlements/presentation/settlements_screen.dart';

import '../../auth_test_support.dart';

const _tripId = '68bed285-c329-4da0-b4a9-6c5990018ac9';
const _tripName = 'Северный маршрут';
const _tripPath = '/api/v1/trips/$_tripId';
const _balancesPath = '$_tripPath/balances';
const _suggestionsPath = '$_tripPath/settlements/suggestions';
const _annaId = '00000000-0000-4000-8000-000000000002';
const _romaId = 'd39239ca-439a-4f60-af05-b3eee9373767';
const _trip = {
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

void main() {
  testWidgets('opens balances and named transfers from the trip card', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final suggestions = Completer<http.Response>();
    final session = testSession(store: MemoryTokenStore(initialTokens), (
      request,
    ) async {
      expect(
        request.headers['authorization'],
        'Bearer ${initialTokens.accessToken}',
      );
      expect(request.url.origin, testBaseUri.origin);
      switch ((request.method, request.url.path)) {
        case ('GET', '/api/v1/users/me'):
          return jsonResponse(200, testUser);
        case ('GET', '/api/v1/trips'):
          return jsonResponse(200, [_trip]);
        case ('GET', _tripPath):
          return jsonResponse(200, _trip);
        case ('GET', _balancesPath):
          expect(request.url.queryParameters, isEmpty);
          return _balances(50050);
        case ('GET', _suggestionsPath):
          expect(request.url.queryParameters, isEmpty);
          return suggestions.future;
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    });
    addTearDown(session.dispose);
    await session.restore();
    await tester.pumpWidget(TravelApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_tripName));
    await tester.pumpAndSettle();
    expect(find.text('Расходы'), findsOneWidget);
    await tester.tap(find.text('Взаиморасчёты'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.descendant(
        of: find.byType(SettlementsScreen),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(find.text('Все рассчитались'), findsNothing);
    suggestions.complete(
      _suggestions(
        transfers: const [
          {'from_user_id': _annaId, 'to_user_id': _romaId, 'amount': 50050},
        ],
        optimal: false,
        hasOpenDisputes: true,
      ),
    );
    await tester.pumpAndSettle();

    final roma = _rowFor('Рома');
    expect(
      find.descendant(of: roma, matching: find.text('+500,50 ₽')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: roma, matching: find.text('Участнику должны')),
      findsOneWidget,
    );
    final anna = _rowFor('Аня');
    expect(
      find.descendant(of: anna, matching: find.text('−500,50 ₽')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: anna, matching: find.text('Участник должен')),
      findsOneWidget,
    );
    expect(find.text('Рекомендуемые переводы'), findsOneWidget);
    expect(find.text('Аня → Рома · 500,50 ₽'), findsOneWidget);
    expect(find.text('Минимальное число переводов'), findsNothing);
    expect(find.text('В поездке есть спорные расходы'), findsOneWidget);
  });

  testWidgets('displays only consistent balances and suggested transfers', (
    tester,
  ) async {
    var balanceReads = 0;
    var suggestionReads = 0;
    final refreshedSuggestions = Completer<http.Response>();
    await _pumpScreen(tester, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', _balancesPath):
          return _balances(++balanceReads == 1 ? 0 : 75000);
        case ('GET', _suggestionsPath):
          if (++suggestionReads > 1) return refreshedSuggestions.future;
          return _suggestions(
            transfers: const [
              {'from_user_id': _annaId, 'to_user_id': _romaId, 'amount': 50000},
            ],
          );
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    }, settle: false);
    await tester.pump();

    expect(balanceReads, 2);
    expect(suggestionReads, 2);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Аня → Рома · 500 ₽'), findsNothing);
    expect(find.text('0 ₽'), findsNothing);
    expect(find.text('Все рассчитались'), findsNothing);

    refreshedSuggestions.complete(
      _suggestions(
        transfers: const [
          {'from_user_id': _annaId, 'to_user_id': _romaId, 'amount': 75000},
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('+750 ₽'), findsOneWidget);
    expect(find.text('−750 ₽'), findsOneWidget);
    expect(find.text('Аня → Рома · 750 ₽'), findsOneWidget);
  });

  testWidgets('shows settled balances and refreshes both responses', (
    tester,
  ) async {
    var balanceReads = 0;
    var suggestionReads = 0;
    await _pumpScreen(tester, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', _balancesPath):
          balanceReads++;
          return _balances(0);
        case ('GET', _suggestionsPath):
          return _suggestions(hasOpenDisputes: ++suggestionReads > 1);
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    });

    expect(find.text('Все рассчитались'), findsOneWidget);
    expect(find.text('Рассчитался'), findsNWidgets(2));
    expect(find.text('0 ₽'), findsNWidgets(2));
    expect(find.text('Рекомендуемые переводы'), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(balanceReads, 2);
    expect(suggestionReads, 2);
    expect(find.text('В поездке есть спорные расходы'), findsOneWidget);
  });

  testWidgets('retries a network error with zero balances already returned', (
    tester,
  ) async {
    var balanceReads = 0;
    var suggestionReads = 0;
    await _pumpScreen(tester, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', _balancesPath):
          balanceReads++;
          return _balances(0);
        case ('GET', _suggestionsPath):
          if (++suggestionReads == 1) throw http.ClientException('Offline');
          return _suggestions();
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    });

    expect(find.text('Не удалось загрузить взаиморасчёты'), findsOneWidget);
    expect(find.text('Все рассчитались'), findsNothing);
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(balanceReads, 2);
    expect(suggestionReads, 2);
    expect(find.text('Все рассчитались'), findsOneWidget);
  });
}

Finder _rowFor(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(Row));

Future<void> _pumpScreen(
  WidgetTester tester,
  MockClientHandler handle, {
  bool settle = true,
}) async {
  final client = MockClient(handle);
  addTearDown(client.close);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: SettlementsScreen(
        repository: HttpSettlementsRepository(client, testBaseUri, _tripId),
        tripName: _tripName,
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

http.Response _balances(int amount) {
  final response = jsonResponse(200, [
    {'user_id': _romaId, 'name': 'Рома', 'balance': amount, 'active': true},
    {'user_id': _annaId, 'name': 'Аня', 'balance': -amount, 'active': true},
  ]);
  return http.Response.bytes(
    response.bodyBytes,
    response.statusCode,
    headers: {...response.headers, 'x-snapshot-revision': '27'},
  );
}

http.Response _suggestions({
  List<Map<String, Object>> transfers = const [],
  bool optimal = true,
  bool hasOpenDisputes = false,
}) => jsonResponse(200, {
  'revision': 11,
  'optimal': optimal,
  'has_open_disputes': hasOpenDisputes,
  'transfers': transfers,
});
