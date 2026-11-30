import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:t_travels/app/app_theme.dart';
import 'package:t_travels/app/travel_app.dart';
import 'package:t_travels/features/expenses/data/http_expenses_repository.dart';
import 'package:t_travels/features/expenses/presentation/expenses_screen.dart';

import '../../auth_test_support.dart';

const _tripId = '68bed285-c329-4da0-b4a9-6c5990018ac9';
const _tripPath = '/api/v1/trips/$_tripId';
const _expensesPath = '$_tripPath/expenses';
const _membersPath = '$_tripPath/members';
const _anna = '00000000-0000-4000-8000-000000000002';
const _ira = '00000000-0000-4000-8000-000000000001';
const _vera = '00000000-0000-4000-8000-000000000003';
const _max = '00000000-0000-4000-8000-000000000004';
const _title = 'Обед в дороге';
const _trip = {
  'id': _tripId,
  'name': 'Северный маршрут',
  'destination': 'Сортавала',
  'start_date': '2027-03-01',
  'end_date': '2027-03-04',
  'budget': 100000,
  'currency': 'RUB',
  'version': 1,
  'role': 'owner',
};
const _members = [
  {'user_id': _anna, 'name': 'Анна', 'role': 'owner'},
  {'user_id': _vera, 'name': 'Вера', 'role': 'member'},
  {'user_id': _ira, 'name': 'Ира', 'role': 'member'},
  {'user_id': _max, 'name': 'Максим', 'role': 'member'},
];

void main() {
  testWidgets(
    'adds 100 rubles for three and displays server shares via the trip card',
    (tester) async {
      _setPhoneSize(tester);
      var postCount = 0;
      var expenseReads = 0;
      final refreshedExpenses = Completer<http.Response>();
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
          case ('GET', _membersPath):
            return _snapshot(_members);
          case ('GET', _expensesPath):
            expect(request.url.queryParameters, {'limit': '20', 'offset': '0'});
            return ++expenseReads == 1
                ? _snapshot([])
                : refreshedExpenses.future;
          case ('POST', _expensesPath):
            postCount++;
            expect(
              request.headers['idempotency-key'],
              matches(RegExp(r'^[\da-f-]{36}$')),
            );
            expect(jsonDecode(utf8.decode(request.bodyBytes)), {
              'title': _title,
              'amount': 10000,
              'date': '2027-03-02',
              'category': 'food',
              'payer_id': _max,
              'split_type': 'equal',
              'participants': [
                {'user_id': _ira},
                {'user_id': _anna},
                {'user_id': _vera},
              ],
            });
            return jsonResponse(201, _expense());
          default:
            fail('Unexpected request: ${request.method} ${request.url}');
        }
      });
      addTearDown(session.dispose);
      await session.restore();
      await tester.pumpWidget(TravelApp(session: session));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_trip['name'] as String));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Расходы'));
      await tester.pumpAndSettle();
      expect(find.text('Пока нет расходов'), findsOneWidget);

      await _fillExpense(tester);
      await _tapFormButton(tester, 'Сохранить расход', settle: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(postCount, 1);
      expect(expenseReads, 2);
      expect(find.text(_title), findsOneWidget);
      expect(find.text('100\u00a0₽'), findsOneWidget);
      expect(_share('Ира', '33,34'), findsOneWidget);
      expect(_share('Анна', '33,33'), findsOneWidget);
      expect(_share('Вера', '33,33'), findsOneWidget);
      expect(find.text('Оплатил Максим'), findsOneWidget);
      expect(find.text('Максим'), findsNothing);

      refreshedExpenses.complete(_snapshot([_expense()], revision: '8'));
      await tester.pumpAndSettle();
      expect(find.text(_title), findsOneWidget);
      expect(_share('Ира', '33,34'), findsOneWidget);
    },
  );

  testWidgets(
    'after a lost response, retry from the reopened form reuses key and body',
    (tester) async {
      final stored = <String, Map<String, Object?>>{};
      final keys = <String>[];
      final bodies = <String>[];
      final client = MockClient((request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', _membersPath):
            return _snapshot(
              keys.isEmpty
                  ? _members
                  : _members.reversed
                        .where(
                          (member) =>
                              member['user_id'] != _ira &&
                              member['user_id'] != _max,
                        )
                        .toList(),
            );
          case ('GET', _expensesPath):
            return _snapshot(stored.values.toList());
          case ('POST', _expensesPath):
            final key = request.headers['idempotency-key']!;
            keys.add(key);
            bodies.add(utf8.decode(request.bodyBytes));
            final expense = stored.putIfAbsent(
              key,
              () => _expense(id: 'expense-${stored.length}'),
            );
            if (keys.length == 1) throw http.ClientException('response lost');
            return jsonResponse(201, expense);
          default:
            fail('Unexpected request: ${request.method} ${request.url}');
        }
      });
      await _pumpExpenses(tester, client);
      await _fillExpense(tester);
      await _tapFormButton(tester, 'Сохранить расход');
      expect(
        find.text('Не удалось подтвердить сохранение расхода.'),
        findsOneWidget,
      );

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text(_title), findsOneWidget);
      await tester.tap(find.text('Продолжить добавление'));
      await tester.pumpAndSettle();
      expect(find.text(_title), findsOneWidget);
      await _tapFormButton(tester, 'Повторить сохранение');
      expect(keys, [keys.first, keys.first]);
      expect(bodies, [bodies.first, bodies.first]);
      expect(stored, hasLength(1));
      expect(find.text(_title), findsOneWidget);
      expect(_share('Участник', '33,34'), findsOneWidget);
    },
  );

  testWidgets('retries a list error and then shows the empty state', (
    tester,
  ) async {
    var calls = 0;
    await _pumpExpenses(
      tester,
      MockClient((request) async {
        if (request.url.path == _membersPath) return _snapshot(_members);
        expect(request.url.path, _expensesPath);
        return ++calls == 1 ? http.Response('', 503) : _snapshot([]);
      }),
    );
    expect(find.text('Не удалось загрузить расходы'), findsOneWidget);
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Пока нет расходов'), findsOneWidget);
  });

  testWidgets('pagination restarts at offset zero when the snapshot changes', (
    tester,
  ) async {
    final queries = <Map<String, String>>[];
    await _pumpExpenses(
      tester,
      MockClient((request) async {
        if (request.url.path == _membersPath) return _snapshot(_members);
        expect(request.url.path, _expensesPath);
        queries.add(request.url.queryParameters);
        switch (queries.length) {
          case 1:
            return _snapshot(
              List.generate(
                20,
                (index) => _expense(id: 'old-$index', title: 'Старый $index'),
              ),
            );
          case 2:
            return http.Response(
              '{"error":{"code":"SNAPSHOT_REVISION_CONFLICT"}}',
              409,
              headers: {'x-snapshot-revision': '8'},
            );
          case 3:
            return _snapshot(
              List.generate(
                20,
                (index) => _expense(id: 'new-$index', title: 'Новый $index'),
              ),
              revision: '8',
            );
          case 4:
            return _snapshot([_expense()], revision: '8');
          default:
            fail('Unexpected expenses page: ${request.url}');
        }
      }),
    );
    expect(find.text('Старый 0'), findsOneWidget);
    await _loadMore(tester);
    expect(find.text('Новый 0'), findsOneWidget);
    expect(find.text('Старый 0'), findsNothing);
    await _loadMore(tester);
    expect(queries, [
      {'limit': '20', 'offset': '0'},
      {'limit': '20', 'offset': '20', 'revision': '7'},
      {'limit': '20', 'offset': '0'},
      {'limit': '20', 'offset': '20', 'revision': '8'},
    ]);
    await tester.scrollUntilVisible(find.text(_title), 400);
    expect(find.text(_title), findsOneWidget);
    expect(find.text('Загрузить ещё'), findsNothing);
  });
}

Finder _share(String member, String amount) => find.descendant(
  of: find.widgetWithText(Row, member),
  matching: find.text('$amount\u00a0₽'),
);

void _setPhoneSize(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _pumpExpenses(WidgetTester tester, http.Client client) async {
  _setPhoneSize(tester);
  addTearDown(client.close);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('ru')],
      home: ExpensesScreen(
        repository: HttpExpensesRepository(client, testBaseUri, _tripId),
        tripName: _trip['name'] as String,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _fillExpense(WidgetTester tester) async {
  await tester.tap(find.text('Добавить расход'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Название'),
    _title,
  );
  await tester.enterText(find.widgetWithText(TextFormField, 'Сумма'), '100,00');

  final date = find.byIcon(Icons.calendar_today_outlined);
  final strings = MaterialLocalizations.of(tester.element(date));
  await tester.tap(date);
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip(strings.inputDateModeButtonLabel));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.descendant(
      of: find.byType(DatePickerDialog),
      matching: find.byType(TextFormField),
    ),
    strings.formatCompactDate(DateTime(2027, 3, 2)),
  );
  await tester.tap(find.text(strings.okButtonLabel));
  await tester.pumpAndSettle();

  await _select(tester, 'Категория', 'Еда');
  await _select(tester, 'Плательщик', 'Максим');
  for (final name in ['Вера', 'Анна', 'Ира']) {
    final checkbox = find.widgetWithText(CheckboxListTile, name);
    await tester.ensureVisible(checkbox);
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
  }
}

Future<void> _select(WidgetTester tester, String label, String value) async {
  await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(value).last);
  await tester.pumpAndSettle();
}

Future<void> _tapFormButton(
  WidgetTester tester,
  String label, {
  bool settle = true,
}) async {
  final button = find.text(label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  if (settle) await tester.pumpAndSettle();
}

Future<void> _loadMore(WidgetTester tester) async {
  final button = find.text('Загрузить ещё');
  await tester.scrollUntilVisible(button, 650);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

http.Response _snapshot(Object value, {String revision = '7'}) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(value)),
      200,
      headers: {
        'content-type': 'application/json; charset=utf-8',
        'x-snapshot-revision': revision,
      },
    );

Map<String, Object?> _expense({
  String id = 'expense-1',
  String title = _title,
}) => {
  'id': id,
  'trip_id': _tripId,
  'created_by': _anna,
  'version': 1,
  'title': title,
  'amount': 10000,
  'category': 'food',
  'payer_id': _max,
  'split_type': 'equal',
  'date': '2027-03-02',
  'description': null,
  'participants': [
    {'user_id': _ira, 'amount': 3334},
    {'user_id': _anna, 'amount': 3333},
    {'user_id': _vera, 'amount': 3333},
  ],
};
