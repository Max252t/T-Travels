import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:t_travels/app/main_tab.dart';
import 'package:t_travels/app/travel_app.dart';

import 'auth_test_support.dart';

const _tripsPath = '/api/v1/trips';
const _firstId = 'aa86b235-3188-4b2c-9262-532a979ed4b1';
const _secondId = '68bed285-c329-4da0-b4a9-6c5990018ac9';

void main() {
  testWidgets(
    'an empty account can retry loading and create its first trip from home',
    (tester) async {
      _phoneSize(tester);
      var listRequests = 0;
      var created = false;
      final session = testSession((request) async {
        return switch ((request.method, request.url.path)) {
          ('POST', '/api/v1/auth/login') => tokenResponse(initialTokens),
          ('GET', '/api/v1/users/me') => jsonResponse(200, testUser),
          ('GET', _tripsPath) when ++listRequests == 1 => http.Response(
            '',
            503,
          ),
          ('GET', _tripsPath) => jsonResponse(200, [
            if (created) _trip(_firstId, 'Казань'),
          ]),
          ('POST', _tripsPath) => jsonResponse(
            201,
            _trip(_firstId, 'Казань', onCreate: () => created = true),
          ),
          ('GET', '/api/v1/notifications') => jsonResponse(200, []),
          (
            'GET',
            '$_tripsPath/$_firstId/members' || '$_tripsPath/$_firstId/expenses',
          ) =>
            _snapshot([]),
          _ => fail(
            'Unexpected request: ${request.method} ${request.url.path}',
          ),
        };
      });
      addTearDown(session.dispose);
      await session.restore();
      await tester.pumpWidget(TravelApp(session: session));
      await _signIn(tester, testUser['email']!);

      expect(find.text('Не удалось загрузить поездки'), findsOneWidget);
      expect(find.text('Пока нет поездок'), findsNothing);
      await tester.tap(find.text('Повторить'));
      await tester.pumpAndSettle();
      expect(find.text('Пока нет поездок'), findsOneWidget);
      expect(find.byTooltip('Аккаунт'), findsOneWidget);

      await _tapTab(tester, MainTab.expenses);
      expect(find.text('Пока нет поездок'), findsOneWidget);
      expect(find.text('Создать поездку'), findsOneWidget);
      await _tapTab(tester, MainTab.home);
      await tester.tap(find.text('Создать поездку'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Название'),
        'Казань',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Куда'),
        'Казань',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Общий бюджет'),
        '3000',
      );
      await _pickDate(tester, 'Дата начала', DateTime(2027, 1, 17));
      await _pickDate(tester, 'Дата окончания', DateTime(2027, 1, 19));
      await tester.tap(find.widgetWithText(FilledButton, 'Создать поездку'));
      await tester.pumpAndSettle();

      expect(created, isTrue);
      expect(listRequests, 3);
      expect(find.text('Мои поездки'), findsOneWidget);
      expect(find.text('Казань'), findsOneWidget);
      await _tapTab(tester, MainTab.expenses);
      expect(_selectorWith('Казань'), findsOneWidget);
      expect(find.text('Пока нет расходов'), findsOneWidget);
    },
  );

  testWidgets(
    'finance tabs share selection, discard late results and reset on sign-out',
    (tester) async {
      _phoneSize(tester);
      final oldExpenses = Completer<http.Response>();
      final financeRequests = <String>[];
      var loginCount = 0;
      final session = testSession((request) async {
        final path = request.url.path;
        switch (path) {
          case '/api/v1/auth/login':
            return tokenResponse(
              ++loginCount == 1 ? initialTokens : rotatedTokens,
            );
          case '/api/v1/auth/logout':
            return noContent();
          case '/api/v1/users/me':
            return jsonResponse(
              200,
              loginCount == 1
                  ? testUser
                  : {
                      'id': '6c120458-a6fd-411a-b3ad-bf92ab770c87',
                      'email': 'anna@example.com',
                      'name': 'Анна',
                    },
            );
          case _tripsPath:
            return jsonResponse(200, [
              if (loginCount == 1) ...[
                _trip(_firstId, 'Казань'),
                _trip(_secondId, 'Тверь'),
              ],
            ]);
          case '/api/v1/notifications':
            return jsonResponse(200, []);
        }
        financeRequests.add(path);
        return switch (path) {
          '$_tripsPath/$_firstId/expenses' => oldExpenses.future,
          '$_tripsPath/$_firstId/members' ||
          '$_tripsPath/$_secondId/expenses' ||
          '$_tripsPath/$_secondId/members' ||
          '$_tripsPath/$_secondId/settlements' => _snapshot([]),
          '$_tripsPath/$_secondId/balances' => _snapshot([
            {'user_id': testUser['id'], 'name': 'Рома в Твери', 'balance': 0},
          ]),
          '$_tripsPath/$_secondId/settlements/suggestions' => jsonResponse(
            200,
            {
              'transfers': [],
              'revision': 1,
              'optimal': true,
              'has_open_disputes': false,
            },
          ),
          _ => fail('Unexpected request: $path'),
        };
      });
      addTearDown(session.dispose);
      await session.restore();
      await tester.pumpWidget(TravelApp(session: session));
      await _signIn(tester, testUser['email']!);

      await _tapTab(tester, MainTab.expenses, settle: false);
      expect(_selectorWith('Казань'), findsOneWidget);
      await tester.tap(find.byKey(const Key('trip-selector')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Выбрать поездку'), findsOneWidget);
      await tester.tap(find.text('Тверь'));
      await tester.pumpAndSettle();
      expect(_selectorWith('Тверь'), findsOneWidget);
      expect(find.text('Пока нет расходов'), findsOneWidget);

      oldExpenses.complete(http.Response('', 503));
      await tester.pumpAndSettle();
      expect(find.text('Пока нет расходов'), findsOneWidget);
      expect(find.textContaining('Не удалось загрузить'), findsNothing);

      await _tapTab(tester, MainTab.debts);
      expect(_selectorWith('Тверь'), findsOneWidget);
      expect(find.text('Рома в Твери'), findsOneWidget);
      await _tapTab(tester, MainTab.history);
      expect(_selectorWith('Тверь'), findsOneWidget);
      expect(find.text('История погашений'), findsOneWidget);
      expect(find.text('Погашений пока нет'), findsOneWidget);
      expect(
        financeRequests,
        unorderedEquals([
          '$_tripsPath/$_firstId/members',
          '$_tripsPath/$_firstId/expenses',
          '$_tripsPath/$_secondId/members',
          '$_tripsPath/$_secondId/expenses',
          '$_tripsPath/$_secondId/balances',
          '$_tripsPath/$_secondId/settlements/suggestions',
          '$_tripsPath/$_secondId/balances',
          '$_tripsPath/$_secondId/settlements/suggestions',
          '$_tripsPath/$_secondId/settlements',
        ]),
      );

      await _tapTab(tester, MainTab.home);
      await tester.tap(find.byTooltip('Аккаунт'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Выйти из аккаунта'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Войти'), findsOneWidget);
      expect(find.byType(MainNavigation), findsNothing);

      await _signIn(tester, 'anna@example.com');
      expect(find.text('Анна'), findsOneWidget);
      expect(find.text('Пока нет поездок'), findsOneWidget);
      await _tapTab(tester, MainTab.history);
      expect(find.byKey(const Key('trip-selector')), findsNothing);
      expect(find.text('Создать поездку'), findsOneWidget);
    },
  );
}

void _phoneSize(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _tapTab(
  WidgetTester tester,
  MainTab tab, {
  bool settle = true,
}) async {
  await tester.tap(
    find.descendant(
      of: find.byType(MainNavigation),
      matching: find.text(tab.label),
    ),
  );
  await tester.pump();
  if (settle) await tester.pumpAndSettle();
}

Finder _selectorWith(String trip) => find.descendant(
  of: find.byKey(const Key('trip-selector')),
  matching: find.text(trip),
);

Future<void> _signIn(WidgetTester tester, String email) async {
  await tester.pumpAndSettle();
  await tester.enterText(find.widgetWithText(TextField, 'Логин'), email);
  await tester.enterText(
    find.widgetWithText(TextField, 'Пароль'),
    'test-password',
  );
  await tester.tap(find.widgetWithText(FilledButton, 'Войти'));
  await tester.pumpAndSettle();
}

Future<void> _pickDate(WidgetTester tester, String label, DateTime date) async {
  final field = find.text(label);
  final strings = MaterialLocalizations.of(tester.element(field));
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip(strings.inputDateModeButtonLabel));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.descendant(
      of: find.byType(DatePickerDialog),
      matching: find.byType(TextFormField),
    ),
    strings.formatCompactDate(date),
  );
  await tester.tap(find.text(strings.okButtonLabel));
  await tester.pumpAndSettle();
}

Map<String, Object> _trip(String id, String name, {VoidCallback? onCreate}) {
  onCreate?.call();
  return {
    'id': id,
    'name': name,
    'destination': name,
    'start_date': '2027-01-17',
    'end_date': '2027-01-19',
    'budget': 300000,
    'currency': 'RUB',
    'version': 1,
    'role': 'owner',
  };
}

http.Response _snapshot(Object body) {
  final response = jsonResponse(200, body);
  return http.Response.bytes(
    response.bodyBytes,
    200,
    headers: {...response.headers, 'x-snapshot-revision': '1'},
  );
}
