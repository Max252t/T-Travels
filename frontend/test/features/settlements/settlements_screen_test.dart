import 'dart:async';
import 'dart:convert';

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
const _historyPath = '$_tripPath/settlements';
const _suggestionsPath = '$_historyPath/suggestions';
const _annaId = '00000000-0000-4000-8000-000000000002';
const _romaId = 'd39239ca-439a-4f60-af05-b3eee9373767';
const _formerId = '00000000-0000-4000-8000-000000000003';
const _paymentDate = '2027-03-02T12:00:00Z';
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
    final suggestions = Completer<http.Response>();
    await _openFromTripCard(tester, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', _balancesPath):
          expect(request.url.queryParameters, isEmpty);
          return _balances(50050);
        case ('GET', _suggestionsPath):
          expect(request.url.queryParameters, isEmpty);
          return suggestions.future;
        case ('GET', _historyPath):
          return _history();
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    }, settle: false);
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
    expect(find.text('Отметить погашение'), findsNothing);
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
        case ('GET', _historyPath):
          return _history();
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
        case ('GET', _historyPath):
          return _history();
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
        case ('GET', _historyPath):
          return _history();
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

  testWidgets('records a partial payment and reloads balances and history', (
    tester,
  ) async {
    final response = Completer<http.Response>();
    var posts = 0;
    var remaining = 50050;
    var failNextHistory = false;
    final payment = _historyEntry(amount: 12345);
    await _openFromTripCard(tester, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', _balancesPath):
          return _balances(remaining);
        case ('GET', _suggestionsPath):
          return _suggestions(
            revision: remaining == 50050 ? 11 : 12,
            transfers: _transfer(remaining),
          );
        case ('GET', _historyPath):
          expect(request.url.queryParameters, {
            'limit': '20',
            'offset': '0',
            'revision': '27',
          });
          if (failNextHistory) {
            failNextHistory = false;
            return http.Response('', 503);
          }
          return _history(remaining == 50050 ? [] : [payment]);
        case ('POST', _historyPath):
          posts++;
          expect(_requestBody(request), {
            'to_user_id': _romaId,
            'amount': 12345,
            'revision': 11,
          });
          expect(request.headers['idempotency-key'], isNotEmpty);
          return response.future;
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    }, user: {...testUser, 'id': _annaId, 'name': 'Аня'});

    expect(find.text('Погашений пока нет'), findsOneWidget);
    await _tap(tester, 'Отметить погашение');
    expect(find.text('Получатель · Рома'), findsOneWidget);
    expect(find.text('Рекомендовано 500,50 ₽'), findsOneWidget);
    expect(
      find.text('Приложение запишет погашение долга внутри поездки.'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextFormField), '500,51');
    await _tap(tester, 'Подтвердить погашение');
    expect(find.text('Введите сумму от 0,01 до 500,50 ₽'), findsOneWidget);
    expect(posts, 0);
    await tester.enterText(find.byType(TextFormField), '123,45');
    await tester.tap(find.text('Подтвердить погашение'));
    await tester.pump();
    final sending = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Записываем погашение…'),
    );
    expect(sending.onPressed, isNull);
    expect(posts, 1);

    remaining -= 12345;
    failNextHistory = true;
    response.complete(jsonResponse(201, payment));
    await tester.pumpAndSettle();
    expect(find.text('Погашение записано'), findsOneWidget);
    expect(find.text('Не удалось загрузить взаиморасчёты'), findsOneWidget);
    await _tap(tester, 'Повторить');
    expect(posts, 1);
    expect(find.text('+377,05 ₽'), findsOneWidget);
    expect(find.text('−377,05 ₽'), findsOneWidget);
    expect(find.text('Аня → Рома · 377,05 ₽'), findsOneWidget);
    expect(find.text('Аня → Рома · 123,45 ₽'), findsOneWidget);
    final dates = MaterialLocalizations.of(
      tester.element(find.text('История погашений')),
    );
    expect(
      find.text(
        dates.formatCompactDate(DateTime.parse(_paymentDate).toLocal()),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'resumes a lost payment response with its original body and key',
    (tester) async {
      final keys = <String>[];
      final bodies = <String>[];
      var recorded = false;
      final payment = _historyEntry(amount: 50000);
      await _pumpScreen(tester, (request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', _balancesPath):
            return _balances(recorded ? 0 : 50000);
          case ('GET', _suggestionsPath):
            return _suggestions(
              revision: recorded ? 12 : 11,
              transfers: recorded ? [] : _transfer(50000),
            );
          case ('GET', _historyPath):
            return _history(recorded ? [payment] : []);
          case ('POST', _historyPath):
            keys.add(request.headers['idempotency-key']!);
            bodies.add(utf8.decode(request.bodyBytes));
            if (!recorded) {
              recorded = true;
              throw http.ClientException('Response lost');
            }
            return jsonResponse(201, payment);
          default:
            fail('Unexpected request: ${request.method} ${request.url}');
        }
      }, currentUserId: _annaId);

      await _tap(tester, 'Отметить погашение');
      await _tap(tester, 'Подтвердить погашение');
      expect(
        find.textContaining('Не удалось подтвердить запись погашения'),
        findsOneWidget,
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, 320));
      await tester.pumpAndSettle();
      expect(find.text('Все рассчитались'), findsOneWidget);
      await _tap(tester, 'Продолжить погашение · Рома');
      expect(
        find.textContaining('Не удалось подтвердить запись погашения'),
        findsOneWidget,
      );
      await _tap(tester, 'Подтвердить погашение');

      expect(keys, [keys.first, keys.first]);
      expect(bodies, [bodies.first, bodies.first]);
      expect(find.text('Погашение записано'), findsOneWidget);
      expect(find.text('Аня → Рома · 500 ₽'), findsOneWidget);
    },
  );

  testWidgets(
    'requires a fresh confirmation after a financial revision conflict',
    (tester) async {
      final keys = <String>[];
      final bodies = <Object?>[];
      final payment = _historyEntry(amount: 40000);
      await _pumpScreen(tester, (request) async {
        final remaining = switch (keys.length) {
          0 => 50000,
          1 => 40000,
          _ => 0,
        };
        switch ((request.method, request.url.path)) {
          case ('GET', _balancesPath):
            return _balances(remaining);
          case ('GET', _suggestionsPath):
            return _suggestions(
              revision: 11 + keys.length,
              transfers: remaining == 0 ? [] : _transfer(remaining),
              hasOpenDisputes: keys.length == 1,
            );
          case ('GET', _historyPath):
            return _history(keys.length == 2 ? [payment] : []);
          case ('POST', _historyPath):
            keys.add(request.headers['idempotency-key']!);
            bodies.add(_requestBody(request));
            return keys.length == 1
                ? errorResponse(409, 'SETTLEMENT_REVISION_CONFLICT')
                : jsonResponse(201, payment);
          default:
            fail('Unexpected request: ${request.method} ${request.url}');
        }
      }, currentUserId: _annaId);

      await _tap(tester, 'Отметить погашение');
      await _tap(tester, 'Подтвердить погашение');
      expect(keys, hasLength(1));
      expect(
        find.textContaining('подтвердите погашение заново'),
        findsOneWidget,
      );
      expect(find.text('Аня → Рома · 400 ₽'), findsOneWidget);
      await _tap(tester, 'Отметить погашение');
      expect(find.text('Рекомендовано 400 ₽'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Подтвердить погашение'),
            )
            .onPressed,
        isNull,
      );
      await _tap(tester, 'Подтверждаю погашение при открытых спорах');
      await _tap(tester, 'Подтвердить погашение');

      expect(keys, hasLength(2));
      expect(keys.last, isNot(keys.first));
      expect(bodies, [
        {'to_user_id': _romaId, 'amount': 50000, 'revision': 11},
        {
          'to_user_id': _romaId,
          'amount': 40000,
          'revision': 12,
          'acknowledge_disputes': true,
        },
      ]);
      expect(find.text('Все рассчитались'), findsOneWidget);
    },
  );

  testWidgets('loads one snapshot when a payment lands before history', (
    tester,
  ) async {
    var balanceReads = 0;
    var suggestionReads = 0;
    final historyRevisions = <String?>[];
    final freshHistory = Completer<http.Response>();
    var recorded = false;
    await _pumpScreen(
      tester,
      (request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', _balancesPath):
            balanceReads++;
            return _balances(
              recorded ? 0 : 50000,
              revision: recorded ? '28' : '27',
            );
          case ('GET', _suggestionsPath):
            suggestionReads++;
            return _suggestions(
              revision: recorded ? 12 : 11,
              transfers: recorded ? [] : _transfer(50000),
            );
          case ('GET', _historyPath):
            expect(request.url.queryParameters['offset'], '0');
            final revision = request.url.queryParameters['revision'];
            historyRevisions.add(revision);
            if (!recorded) {
              expect(revision, '27');
              recorded = true;
              return errorResponse(409, 'SNAPSHOT_REVISION_CONFLICT');
            }
            expect(revision, '28');
            return freshHistory.future;
          default:
            fail('Unexpected request: ${request.method} ${request.url}');
        }
      },
      currentUserId: _annaId,
      settle: false,
    );
    await tester.pump();

    expect(balanceReads, 2);
    expect(suggestionReads, 2);
    expect(historyRevisions, ['27', '28']);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Отметить погашение'), findsNothing);
    expect(find.text('Аня → Рома · 500 ₽'), findsNothing);

    freshHistory.complete(_history([_historyEntry(amount: 50000)], '28'));
    await tester.pumpAndSettle();
    expect(find.text('Все рассчитались'), findsOneWidget);
    expect(find.text('История погашений'), findsOneWidget);
    expect(find.text('Аня → Рома · 500 ₽'), findsOneWidget);
    expect(find.text('Отметить погашение'), findsNothing);
  });

  testWidgets('restarts history after a page snapshot conflict', (
    tester,
  ) async {
    final queries = <Map<String, String>>[];
    await _pumpScreen(tester, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', _balancesPath):
          return _balances(
            0,
            includeFormer: true,
            revision: queries.length < 2 ? '58' : '59',
          );
        case ('GET', _suggestionsPath):
          return _suggestions();
        case ('GET', _historyPath):
          queries.add(request.url.queryParameters);
          return switch (queries.length) {
            1 => _history(
              List.generate(
                20,
                (index) => _historyEntry(
                  id: 'old-$index',
                  fromUserId: _formerId,
                  amount: 10000 + index,
                ),
              ),
              '58',
            ),
            2 => errorResponse(409, 'SNAPSHOT_REVISION_CONFLICT'),
            _ => _history([
              _historyEntry(fromUserId: _formerId, amount: 15000),
            ], '59'),
          };
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    });

    expect(find.text('Лена → Рома · 100 ₽'), findsOneWidget);
    await tester.ensureVisible(find.text('Загрузить ещё переводы'));
    await tester.pumpAndSettle();
    await _tap(tester, 'Загрузить ещё переводы');
    expect(queries, [
      {'limit': '20', 'offset': '0', 'revision': '58'},
      {'limit': '20', 'offset': '20', 'revision': '58'},
      {'limit': '20', 'offset': '0', 'revision': '59'},
    ]);
    expect(find.text('Лена → Рома · 100 ₽'), findsNothing);
    expect(find.text('Лена → Рома · 150 ₽'), findsOneWidget);
  });
}

Finder _rowFor(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(Row));

Future<void> _pumpScreen(
  WidgetTester tester,
  MockClientHandler handle, {
  bool settle = true,
  String? currentUserId,
}) async {
  final client = MockClient(handle);
  addTearDown(client.close);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: SettlementsScreen(
        repository: HttpSettlementsRepository(client, testBaseUri, _tripId),
        tripName: _tripName,
        currentUserId: currentUserId,
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

Future<void> _openFromTripCard(
  WidgetTester tester,
  MockClientHandler handle, {
  bool settle = true,
  Map<String, String> user = testUser,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final session = testSession(store: MemoryTokenStore(initialTokens), (
    request,
  ) async {
    expect(
      request.headers['authorization'],
      'Bearer ${initialTokens.accessToken}',
    );
    expect(request.url.origin, testBaseUri.origin);
    return switch ((request.method, request.url.path)) {
      ('GET', '/api/v1/users/me') => jsonResponse(200, user),
      ('GET', '/api/v1/trips') => jsonResponse(200, [_trip]),
      ('GET', _tripPath) => jsonResponse(200, _trip),
      _ => handle(request),
    };
  });
  addTearDown(session.dispose);
  await session.restore();
  await tester.pumpWidget(TravelApp(session: session));
  await tester.pumpAndSettle();
  await _tap(tester, _tripName);
  expect(find.text('Расходы'), findsOneWidget);
  await tester.tap(find.text('Взаиморасчёты'));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Object? _requestBody(http.Request request) =>
    jsonDecode(utf8.decode(request.bodyBytes));

List<Map<String, Object>> _transfer(int amount) => [
  {'from_user_id': _annaId, 'to_user_id': _romaId, 'amount': amount},
];

http.Response _balances(
  int amount, {
  bool includeFormer = false,
  String revision = '27',
}) => _snapshot([
  {'user_id': _romaId, 'name': 'Рома', 'balance': amount, 'active': true},
  {'user_id': _annaId, 'name': 'Аня', 'balance': -amount, 'active': true},
  if (includeFormer)
    {'user_id': _formerId, 'name': 'Лена', 'balance': 0, 'active': false},
], revision: revision);

Map<String, Object> _historyEntry({
  String id = '3e3973d8-a4d9-4b1f-a310-fb75bb007b7f',
  String fromUserId = _annaId,
  required int amount,
}) => {
  'id': id,
  'trip_id': _tripId,
  'from_user_id': fromUserId,
  'to_user_id': _romaId,
  'amount': amount,
  'created_at': _paymentDate,
};

http.Response _history([
  List<Map<String, Object>> entries = const [],
  String revision = '27',
]) => _snapshot(entries, revision: revision);

http.Response _snapshot(Object body, {required String revision}) {
  final response = jsonResponse(200, body);
  return http.Response.bytes(
    response.bodyBytes,
    response.statusCode,
    headers: {...response.headers, 'x-snapshot-revision': revision},
  );
}

http.Response _suggestions({
  List<Map<String, Object>> transfers = const [],
  int revision = 11,
  bool optimal = true,
  bool hasOpenDisputes = false,
}) => jsonResponse(200, {
  'revision': revision,
  'optimal': optimal,
  'has_open_disputes': hasOpenDisputes,
  'transfers': transfers,
});
