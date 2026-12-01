import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:t_travels/app/app_theme.dart';
import 'package:t_travels/app/main_tab.dart';
import 'package:t_travels/app/travel_app.dart';
import 'package:t_travels/features/auth/application/auth_session.dart';
import 'package:t_travels/features/expenses/data/http_expenses_repository.dart';
import 'package:t_travels/features/expenses/domain/expense.dart';
import 'package:t_travels/features/expenses/domain/expense_draft.dart';
import 'package:t_travels/features/expenses/presentation/expenses_screen.dart';

import '../../auth_test_support.dart';

const _tripId = '68bed285-c329-4da0-b4a9-6c5990018ac9';
const _tripPath = '/api/v1/trips/$_tripId';
const _expensesPath = '$_tripPath/expenses';
const _expensePath = '$_expensesPath/expense-1';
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
  testWidgets('author manages a receipt from the trip expense details', (
    tester,
  ) async {
    const receiptPath = '$_expensePath/receipt';
    _setPhoneSize(tester);
    final temp = Directory.systemTemp.createTempSync('receipt_navigation_');
    final photo = File('${temp.path}/receipt.png')
      ..writeAsBytesSync(_receiptPng);
    addTearDown(() {
      photo.deleteSync();
      temp.deleteSync();
    });
    const picker = MethodChannel('plugins.flutter.io/image_picker');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'pickImage');
      return photo.path;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));

    final trip = {..._trip, 'role': 'member'};
    final mutations = <(String, String)>[];
    Map<String, Object?>? receipt;
    Map<String, Object?> expense() => {..._expense(), 'receipt': ?receipt};
    final session = testSession(store: MemoryTokenStore(initialTokens), (
      request,
    ) async {
      expect(
        request.headers['authorization'],
        'Bearer ${initialTokens.accessToken}',
      );
      switch ((request.method, request.url.path)) {
        case ('GET', '/api/v1/users/me'):
          return jsonResponse(200, {...testUser, 'id': _anna});
        case ('GET', '/api/v1/trips'):
          return jsonResponse(200, [trip]);
        case ('GET', _tripPath):
          return jsonResponse(200, trip);
        case ('GET', _membersPath):
          return _snapshot(_members);
        case ('GET', _expensesPath):
          return _snapshot([expense()]);
        case ('GET', _expensePath):
          return jsonResponse(200, expense());
        case ('GET', receiptPath):
          expect(receipt, isNotNull);
          return http.Response.bytes(_receiptPng, 200);
        case ('POST', receiptPath):
          mutations.add(('POST', request.headers['idempotency-key']!));
          receipt = _receiptMetadata(mutations.length == 1 ? 10 : 11);
          return jsonResponse(201, receipt!);
        case ('DELETE', receiptPath):
          mutations.add(('DELETE', request.headers['idempotency-key']!));
          receipt = null;
          return noContent();
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    });
    addTearDown(session.dispose);
    await session.restore();
    await _openTripExpense(tester, session);
    expect(find.text('Добавить чек'), findsOneWidget);
    expect(find.text('Оспорить расход'), findsOneWidget);

    await _tapText(tester, 'Добавить чек');
    await _saveReceiptPhoto(tester);
    expect(find.text('Фото чека добавлено'), findsOneWidget);
    await tester.tap(find.byTooltip('Назад'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Чек от 10'), findsOneWidget);
    expect(find.text('Добавить чек'), findsNothing);

    await _tapText(tester, 'Фото чека');
    expect(find.text('Чек'), findsOneWidget);
    await tester.tap(find.byTooltip('Действия с чеком'));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Заменить фото');
    await _saveReceiptPhoto(tester);
    expect(find.text('Чек'), findsOneWidget);
    await tester.tap(find.byTooltip('Назад'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Чек от 11'), findsOneWidget);

    await _tapText(tester, 'Фото чека');
    await tester.tap(find.byTooltip('Действия с чеком'));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Удалить фото');
    await _tapText(tester, 'Удалить');
    await tester.tap(find.byTooltip('Назад'));
    await tester.pumpAndSettle();
    expect(find.text('Добавить чек'), findsOneWidget);
    expect(find.text('Фото чека'), findsNothing);
    expect(mutations.map((request) => request.$1), ['POST', 'POST', 'DELETE']);
    expect(mutations.map((request) => request.$2).toSet(), hasLength(3));
  });

  for (final (label, role, canEdit) in [
    ('organizer who did not create the expense', 'owner', true),
    ('participant who did not create the expense', 'member', false),
  ]) {
    testWidgets('$label can view the receipt with the correct actions', (
      tester,
    ) async {
      _setPhoneSize(tester);
      final trip = {..._trip, 'role': role};
      final expense = {..._expense(), 'receipt': _receiptMetadata(10)};
      var receiptReads = 0;
      final session = testSession(store: MemoryTokenStore(initialTokens), (
        request,
      ) async {
        expect(request.method, 'GET');
        return switch (request.url.path) {
          '/api/v1/users/me' => jsonResponse(200, {...testUser, 'id': _ira}),
          '/api/v1/trips' => jsonResponse(200, [trip]),
          _tripPath => jsonResponse(200, trip),
          _membersPath => _snapshot(_members),
          _expensesPath => _snapshot([expense]),
          _expensePath => jsonResponse(200, expense),
          '$_expensePath/receipt' => http.Response.bytes(
            _receiptPng,
            200,
            headers: {'x-test-receipt-read': '${++receiptReads}'},
          ),
          _ => fail('Unexpected request: ${request.method} ${request.url}'),
        };
      });
      addTearDown(session.dispose);
      await session.restore();
      await _openTripExpense(tester, session);

      await _tapText(tester, 'Фото чека');
      expect(find.text('Чек'), findsOneWidget);
      expect(receiptReads, 1);
      final menu = find.byTooltip('Действия с чеком');
      expect(menu, canEdit ? findsOneWidget : findsNothing);
      if (canEdit) {
        await tester.tap(menu);
        await tester.pumpAndSettle();
        expect(find.text('Заменить фото'), findsOneWidget);
        expect(find.text('Удалить фото'), findsOneWidget);
      }
    });
  }
  testWidgets('opens current expense details from the authorized trip list', (
    tester,
  ) async {
    _setPhoneSize(tester);
    final membersResponse = Completer<http.Response>();
    final session = testSession(store: MemoryTokenStore(initialTokens), (
      request,
    ) async {
      expect(
        request.headers['authorization'],
        'Bearer ${initialTokens.accessToken}',
      );
      switch ((request.method, request.url.path)) {
        case ('GET', '/api/v1/users/me'):
          return jsonResponse(200, testUser);
        case ('GET', '/api/v1/trips'):
          return jsonResponse(200, [_trip]);
        case ('GET', _tripPath):
          return jsonResponse(200, _trip);
        case ('GET', _membersPath):
          return membersResponse.future;
        case ('GET', _expensesPath):
          return _snapshot([_expense()]);
        case ('GET', _expensePath):
          return jsonResponse(200, {
            ..._expense(title: 'Актуальный обед'),
            'description': 'Чай и обед',
          });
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
    await tester.tap(find.text(_title));
    await tester.pumpAndSettle();

    expect(find.text('Актуальный обед'), findsOneWidget);
    expect(find.text('Чай и обед'), findsOneWidget);
    expect(find.textContaining('Еда · Оплатил Участник'), findsOneWidget);
    membersResponse.complete(_snapshot(_members));
    await tester.pumpAndSettle();
    expect(find.textContaining('Еда · Оплатил Максим'), findsOneWidget);
    expect(_share('Ира', '33,34'), findsOneWidget);
    expect(find.text('Редактировать расход'), findsOneWidget);
    expect(find.text('Удалить расход'), findsOneWidget);
    await _tapFormButton(tester, 'К расходам');
    expect(find.text(_title), findsOneWidget);
  });

  testWidgets('confirms deletion, reviews a conflict and refreshes the list', (
    tester,
  ) async {
    _setPhoneSize(tester);
    final deletes = <http.Request>[];
    var listed = _expense();
    var removed = false;
    var listReads = 0;
    final session = testSession(store: MemoryTokenStore(initialTokens), (
      request,
    ) async {
      expect(
        request.headers['authorization'],
        'Bearer ${initialTokens.accessToken}',
      );
      switch ((request.method, request.url.path)) {
        case ('GET', '/api/v1/users/me'):
          return jsonResponse(200, testUser);
        case ('GET', '/api/v1/trips'):
          return jsonResponse(200, [_trip]);
        case ('GET', _membersPath):
          return _snapshot(_members);
        case ('GET', _expensesPath):
          listReads++;
          return _snapshot([
            if (!removed) listed,
          ], revision: '${listReads + 6}');
        case ('GET', _expensePath):
          return jsonResponse(200, listed);
        case ('DELETE', _expensePath):
          expect(request.body, isEmpty);
          deletes.add(request);
          switch (deletes.length) {
            case 1:
              listed = {...listed, 'version': 2, 'title': 'Актуальный обед'};
              return errorResponse(409, 'VERSION_CONFLICT');
            case 2:
              return errorResponse(409, 'EXPENSE_DISPUTE_OPEN');
            case 3:
              removed = true;
              throw http.ClientException('response lost');
            default:
              return http.Response('', 204);
          }
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    });
    addTearDown(session.dispose);
    await session.restore();
    await tester.pumpWidget(TravelApp(session: session));
    await tester.pumpAndSettle();
    await _tapFormButton(tester, MainTab.expenses.label);
    await _tapFormButton(tester, _title);

    await _tapFormButton(tester, 'Удалить расход');
    expect(find.text('Удалить расход?'), findsOneWidget);
    await _tapFormButton(tester, 'Отмена');
    expect(deletes, isEmpty);

    await _tapFormButton(tester, 'Удалить расход');
    await _tapFormButton(tester, 'Удалить');
    expect(find.text('Актуальный обед'), findsOneWidget);
    expect(find.text('Расход уже был изменён'), findsOneWidget);
    expect(find.text('Удалить расход'), findsNothing);
    expect(deletes.single.url.queryParameters, {'version': '1'});
    await _tapFormButton(tester, 'Я сверил данные');

    await _tapFormButton(tester, 'Удалить расход');
    await _tapFormButton(tester, 'Удалить');
    expect(
      find.text('Расход нельзя удалить, пока по нему открыт спор.'),
      findsOneWidget,
    );
    expect(deletes[1].url.queryParameters, {'version': '2'});
    expect(
      deletes[1].headers['idempotency-key'],
      isNot(deletes[0].headers['idempotency-key']),
    );

    await _tapFormButton(tester, 'Удалить расход');
    await _tapFormButton(tester, 'Удалить');
    await _tapFormButton(tester, 'Повторить удаление');
    expect(deletes[3].url, deletes[2].url);
    expect(
      deletes[3].headers['idempotency-key'],
      deletes[2].headers['idempotency-key'],
    );
    expect(find.text('Пока нет расходов'), findsOneWidget);
    expect(listReads, 3);
  });

  for (final isAuthor in [true, false]) {
    testWidgets('member sees management actions only as author ($isAuthor)', (
      tester,
    ) async {
      final expense = {
        ..._expense(),
        'created_by': isAuthor ? testUser['id'] : _anna,
      };
      final session = testSession(store: MemoryTokenStore(initialTokens), (
        request,
      ) async {
        return switch ((request.method, request.url.path)) {
          ('GET', '/api/v1/users/me') => jsonResponse(200, testUser),
          ('GET', '/api/v1/trips') => jsonResponse(200, [
            {..._trip, 'role': 'member'},
          ]),
          ('GET', _membersPath) => _snapshot(_members),
          ('GET', _expensesPath) => _snapshot([expense]),
          ('GET', _expensePath) => jsonResponse(200, expense),
          _ => fail('Unexpected request: ${request.method} ${request.url}'),
        };
      });
      _setPhoneSize(tester);
      addTearDown(session.dispose);
      await session.restore();
      await tester.pumpWidget(TravelApp(session: session));
      await tester.pumpAndSettle();
      await _tapFormButton(tester, MainTab.expenses.label);
      await _tapFormButton(tester, _title);

      final actions = isAuthor ? findsOneWidget : findsNothing;
      expect(find.text('Редактировать расход'), actions);
      expect(find.text('Удалить расход'), actions);
      expect(find.text('Оспорить расход'), findsOneWidget);
    });
  }

  testWidgets(
    'reviews a conflict and then edits percentage shares from the list',
    (tester) async {
      _setPhoneSize(tester);
      var listed = {..._expense(), 'created_by': testUser['id']};
      var listReads = 0;
      var detailReads = 0;
      final patches = <http.Request>[];
      final session = testSession(store: MemoryTokenStore(initialTokens), (
        request,
      ) async {
        expect(
          request.headers['authorization'],
          'Bearer ${initialTokens.accessToken}',
        );
        switch ((request.method, request.url.path)) {
          case ('GET', '/api/v1/users/me'):
            return jsonResponse(200, testUser);
          case ('GET', '/api/v1/trips'):
            return jsonResponse(200, [
              {..._trip, 'role': 'member'},
            ]);
          case ('GET', _membersPath):
            return _snapshot(_members);
          case ('GET', _expensesPath):
            listReads++;
            return _snapshot([listed], revision: '${listReads + 6}');
          case ('GET', _expensePath):
            detailReads++;
            return jsonResponse(200, listed);
          case ('PATCH', _expensePath):
            patches.add(request);
            if (patches.length == 1) {
              listed = {...listed, 'title': 'Актуальный обед', 'version': 2};
              return jsonResponse(409, {
                'error': {
                  'code': 'VERSION_CONFLICT',
                  'message': 'Расход уже был изменён',
                },
              });
            }
            listed = {
              ...listed,
              'version': 3,
              'split_type': 'percentage',
              'participants': [
                {'user_id': _ira, 'amount': 2500, 'basis_points': 2500},
                {'user_id': _anna, 'amount': 2500, 'basis_points': 2500},
                {'user_id': _vera, 'amount': 5000, 'basis_points': 5000},
              ],
            };
            return jsonResponse(200, listed);
          default:
            fail('Unexpected request: ${request.method} ${request.url}');
        }
      });
      addTearDown(session.dispose);
      await session.restore();
      await tester.pumpWidget(TravelApp(session: session));
      await tester.pumpAndSettle();
      await _tapFormButton(tester, MainTab.expenses.label);
      await _tapFormButton(tester, _title);
      await _tapFormButton(tester, 'Редактировать расход');
      await _enterField(tester, 'Сумма', '120');
      await _tapFormButton(tester, 'Сохранить правку');
      expect(find.text('Расход уже был изменён'), findsOneWidget);
      expect(find.text('Ваша правка'), findsOneWidget);
      expect(find.text('Актуальные данные'), findsOneWidget);
      expect(find.text('Обед в дороге · 120 ₽'), findsOneWidget);
      expect(find.text('Актуальный обед · 100 ₽'), findsOneWidget);
      expect(detailReads, 2);
      expect(patches, hasLength(1));
      expect(jsonDecode(patches.first.body), {'version': 1, 'amount': 12000});
      await _tapFormButton(tester, 'Вернуться к актуальному расходу');

      await _tapFormButton(tester, 'Редактировать расход');
      await _tapFormButton(tester, 'Доли');
      await _select<ExpenseSplitType>(tester, 'Способ деления', 'По процентам');
      await _enterField(tester, 'Доля · Ира', '25');
      await _enterField(tester, 'Доля · Анна', '25');
      await _enterField(tester, 'Доля · Вера', '50');
      await _tapFormButton(tester, 'Сохранить правку');

      expect(patches, hasLength(2));
      expect(
        patches.last.headers['idempotency-key'],
        isNot(patches.first.headers['idempotency-key']),
      );
      expect(jsonDecode(patches.last.body), {
        'version': 2,
        'split_type': 'percentage',
        'participants': [
          {'user_id': _ira, 'basis_points': 2500},
          {'user_id': _anna, 'basis_points': 2500},
          {'user_id': _vera, 'basis_points': 5000},
        ],
      });
      expect(find.text('50 %'), findsOneWidget);
      await _tapFormButton(tester, 'К расходам');
      expect(find.text('Актуальный обед'), findsOneWidget);
      expect(_share('Вера', '50'), findsOneWidget);
      expect(listReads, 3);
    },
  );

  for (final removedBeforeRetry in [false, true]) {
    testWidgets(
      removedBeforeRetry
          ? 'returns to a refreshed list when the edited expense has been deleted'
          : 'replays an edit after switching tabs and only retries its read',
      (tester) async {
        _setPhoneSize(tester);
        var listed = _expense();
        late Map<String, Object?> originalResult;
        var detailReads = 0;
        var listReads = 0;
        var removed = false;
        final patches = <http.Request>[];
        final session = testSession(store: MemoryTokenStore(initialTokens), (
          request,
        ) async {
          switch ((request.method, request.url.path)) {
            case ('GET', '/api/v1/users/me'):
              return jsonResponse(200, testUser);
            case ('GET', '/api/v1/trips'):
              return jsonResponse(200, [_trip]);
            case ('GET', '/api/v1/notifications'):
              return jsonResponse(200, []);
            case ('GET', _membersPath):
              return _snapshot(_members);
            case ('GET', _expensesPath):
              listReads++;
              return _snapshot([if (!removed) listed]);
            case ('GET', _expensePath):
              if (++detailReads == 3) throw http.ClientException('read lost');
              if (removed) return errorResponse(404, 'EXPENSE_NOT_FOUND');
              return jsonResponse(200, listed);
            case ('PATCH', _expensePath):
              patches.add(request);
              if (patches.length == 1) {
                originalResult = {
                  ...listed,
                  'version': 2,
                  'amount': 12000,
                  'participants': [
                    for (final id in [_ira, _anna, _vera])
                      {'user_id': id, 'amount': 4000},
                  ],
                };
                listed = originalResult;
                throw http.ClientException('response lost');
              }
              return jsonResponse(200, originalResult);
            default:
              fail('Unexpected request: ${request.method} ${request.url}');
          }
        });
        addTearDown(session.dispose);
        await session.restore();
        await tester.pumpWidget(TravelApp(session: session));
        await tester.pumpAndSettle();
        await _tapFormButton(tester, MainTab.expenses.label);
        await _tapFormButton(tester, _title);
        await _tapFormButton(tester, 'Редактировать расход');
        await _enterField(tester, 'Сумма', '120');
        await _tapFormButton(tester, 'Сохранить правку');
        expect(find.text('Повторить сохранение'), findsOneWidget);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await _tapFormButton(tester, 'К расходам');
        await _tapFormButton(tester, MainTab.home.label);
        listed = {...listed, 'version': 3, 'title': 'Актуальный обед'};

        await _tapFormButton(tester, MainTab.expenses.label);
        await _tapFormButton(tester, 'Актуальный обед');
        expect(detailReads, 2);
        await _tapFormButton(tester, 'Редактировать расход');
        await _tapFormButton(tester, 'Повторить сохранение');

        expect(patches, hasLength(2));
        expect(jsonDecode(patches.first.body), {'version': 1, 'amount': 12000});
        expect(patches.last.body, patches.first.body);
        expect(
          patches.last.headers['idempotency-key'],
          patches.first.headers['idempotency-key'],
        );
        expect(detailReads, 3);
        expect(
          find.text(
            'Правка сохранена. Не удалось загрузить актуальный расход.',
          ),
          findsOneWidget,
        );

        final readsBeforeRetry = listReads;
        removed = removedBeforeRetry;
        await _tapFormButton(tester, 'Повторить загрузку');
        expect(detailReads, 4);
        expect(patches, hasLength(2));
        if (removed) {
          expect(listReads, readsBeforeRetry + 1);
          expect(find.text('Пока нет расходов'), findsOneWidget);
          expect(find.text('Актуальный обед'), findsNothing);
          expect(find.text('Повторить загрузку'), findsNothing);
          return;
        }
        expect(find.text('Актуальный обед'), findsOneWidget);
        expect(find.text(_title), findsNothing);
        await _tapFormButton(tester, 'К расходам');
        expect(find.text('Актуальный обед'), findsOneWidget);
        expect(_share('Вера', '40'), findsOneWidget);
      },
    );
  }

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

  testWidgets('a lost expense response can be retried after switching tabs', (
    tester,
  ) async {
    _setPhoneSize(tester);
    final stored = <String, Map<String, Object?>>{};
    final posts = <(String, String)>[];
    final session = testSession(store: MemoryTokenStore(initialTokens), (
      request,
    ) async {
      switch ((request.method, request.url.path)) {
        case ('GET', '/api/v1/users/me'):
          return jsonResponse(200, testUser);
        case ('GET', '/api/v1/trips'):
          return jsonResponse(200, [_trip]);
        case ('GET', '/api/v1/notifications'):
          return jsonResponse(200, []);
        case ('GET', _membersPath):
          return _snapshot(_members);
        case ('GET', _expensesPath):
          return _snapshot(stored.values.toList());
        case ('POST', _expensesPath):
          final key = request.headers['idempotency-key']!;
          posts.add((key, utf8.decode(request.bodyBytes)));
          final expense = stored.putIfAbsent(
            key,
            () => _expense(id: 'expense-${stored.length}'),
          );
          if (posts.length == 1) throw http.ClientException('response lost');
          return jsonResponse(201, expense);
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    });
    addTearDown(session.dispose);
    await session.restore();
    await tester.pumpWidget(TravelApp(session: session));
    await tester.pumpAndSettle();

    Future<void> tapTab(MainTab tab) async {
      await tester.tap(
        find.descendant(
          of: find.byType(MainNavigation),
          matching: find.text(tab.label),
        ),
      );
      await tester.pumpAndSettle();
    }

    await tapTab(MainTab.expenses);
    await _fillExpense(tester);
    await _tapFormButton(tester, 'Сохранить расход');
    expect(
      find.text('Не удалось подтвердить сохранение расхода.'),
      findsOneWidget,
    );
    expect(stored, hasLength(1));
    expect(posts, hasLength(1));

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tapTab(MainTab.home);
    await tapTab(MainTab.expenses);
    expect(find.text(_title), findsOneWidget);
    await tester.tap(find.text('Продолжить добавление'));
    await tester.pumpAndSettle();
    await _tapFormButton(tester, 'Повторить сохранение');

    expect(posts, [posts.first, posts.first]);
    expect(stored, hasLength(1));
    expect(find.text(_title), findsOneWidget);
    expect(find.text('Продолжить добавление'), findsNothing);
  });

  for (final (type, label, field, shares) in [
    ('exact', 'По суммам', 'amount', [5750, 1750, 2500]),
    ('percentage', 'По процентам', 'basis_points', [3333, 3333, 3334]),
  ]) {
    testWidgets('$type validates totals and retries with restored shares', (
      tester,
    ) async {
      final posts = <http.Request>[];
      final refreshedExpenses = Completer<http.Response>();
      // 100.01 rubles in percentage mode exercises server-side cent rounding.
      final total = type == 'exact' ? 10000 : 10001;
      final responseShares = type == 'exact' ? shares : [3333, 3333, 3335];
      final client = MockClient((request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', _membersPath):
            return _snapshot(
              posts.isEmpty ? _members : _members.reversed.toList(),
            );
          case ('GET', _expensesPath):
            return posts.length < 2 ? _snapshot([]) : refreshedExpenses.future;
          case ('POST', _expensesPath):
            posts.add(request);
            if (posts.length == 1) throw http.ClientException('response lost');
            return jsonResponse(201, {
              ..._expense(),
              'amount': total,
              'split_type': type,
              'participants': [
                for (final (index, id) in [_ira, _anna, _vera].indexed)
                  {'user_id': id, 'amount': responseShares[index]},
              ],
            });
          default:
            fail('Unexpected request: ${request.method} ${request.url}');
        }
      });
      await _pumpExpenses(tester, client);
      await _fillExpense(tester);
      if (type == 'percentage') {
        await _enterField(tester, 'Сумма', '100,01');
      }
      await _select<ExpenseSplitType>(tester, 'Способ деления', label);

      final (ira, anna, vera) = type == 'exact'
          ? ('57,50', '17,50', '25')
          : ('33,33', '33,33', '33,34');
      await _enterField(tester, 'Доля · Ира', ira);
      await _enterField(tester, 'Доля · Анна', anna);
      final unit = type == 'exact' ? '₽' : '%';
      expect(
        find.text('Осталось распределить $vera\u00a0$unit'),
        findsOneWidget,
      );
      await _enterField(tester, 'Доля · Вера', '1');
      await _tapFormButton(tester, 'Сохранить расход');
      expect(posts, isEmpty);

      await _enterField(tester, 'Доля · Вера', '0100');
      expect(find.textContaining('Превышение на'), findsOneWidget);
      await _tapFormButton(tester, 'Сохранить расход');
      expect(posts, isEmpty);

      await _enterField(tester, 'Доля · Вера', '0,001');
      await _tapFormButton(tester, 'Сохранить расход');
      expect(posts, isEmpty);

      await _enterField(tester, 'Доля · Вера', vera);
      expect(find.text('Распределено полностью'), findsOneWidget);
      await _tapFormButton(tester, 'Сохранить расход');
      expect(posts, hasLength(1));
      expect(jsonDecode(utf8.decode(posts.single.bodyBytes)), {
        'title': _title,
        'amount': total,
        'date': '2027-03-02',
        'category': 'food',
        'payer_id': _max,
        'split_type': type,
        'participants': [
          for (final (index, id) in [_ira, _anna, _vera].indexed)
            {'user_id': id, field: shares[index]},
        ],
      });

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Продолжить добавление'));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      for (final (name, share) in [
        ('Ира', ira),
        ('Анна', anna),
        ('Вера', vera),
      ]) {
        expect(
          find.widgetWithText(TextFormField, 'Доля · $name'),
          findsOneWidget,
        );
        final value = tester
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Доля · $name'),
            )
            .initialValue;
        expect(value, share);
      }
      await _tapFormButton(tester, 'Повторить сохранение');
      expect(posts, hasLength(2));
      final key = posts.first.headers['idempotency-key'];
      expect(key, isNotEmpty);
      expect(posts.last.headers['idempotency-key'], key);
      expect(posts.last.bodyBytes, posts.first.bodyBytes);
      expect(_share('Вера', type == 'exact' ? '25' : '33,35'), findsOneWidget);
      refreshedExpenses.complete(_snapshot([]));
      await tester.pumpAndSettle();
    });
  }

  test('changed split type, participants or shares get another key', () {
    final draft = ExpenseDraft();
    final details = (
      title: _title,
      amountKopecks: 10000,
      date: DateTime(2027, 3, 2),
      category: 'food',
      payerId: _max,
    );
    final attempt = ExpenseInput(details, ExpenseSplitType.exact, {
      _ira: 5000,
      _anna: 5000,
    });
    final original = draft.recordAttempt(attempt);
    final otherKeys = [
      draft.recordAttempt(
        ExpenseInput(details, ExpenseSplitType.percentage, {
          _ira: 5000,
          _anna: 5000,
        }),
      ),
      draft.recordAttempt(
        ExpenseInput(details, ExpenseSplitType.exact, {
          _ira: 5000,
          _vera: 5000,
        }),
      ),
      draft.recordAttempt(
        ExpenseInput(details, ExpenseSplitType.exact, {
          _ira: 5001,
          _anna: 4999,
        }),
      ),
    ];
    expect({original, ...otherKeys}, hasLength(4));
    expect(
      draft.recordAttempt(
        ExpenseInput(details, ExpenseSplitType.exact, {
          _anna: 5000,
          _ira: 5000,
        }),
      ),
      original,
    );
  });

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

final _receiptPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAIAAAA2iEnWAAAAEklEQVR4nGP4f1dX'
  'QECAAYUCAFDfBqyNZs1rAAAAAElFTkSuQmCC',
);

Map<String, Object?> _receiptMetadata(int day) => {
  'content_type': 'image/png',
  'size_bytes': _receiptPng.length,
  'updated_at': '2027-03-${day}T12:00:00Z',
};

Future<void> _openTripExpense(WidgetTester tester, AuthSession session) async {
  await tester.pumpWidget(TravelApp(session: session));
  await tester.pumpAndSettle();
  await _tapText(tester, _trip['name'] as String);
  await _tapText(tester, 'Расходы');
  await _tapText(tester, _title);
}

Future<void> _tapText(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Future<void> _saveReceiptPhoto(WidgetTester tester) async {
  final save = find.text('Сохранить фото');
  await tester.runAsync(() async {
    await tester.tap(find.text('Прикрепить фото'));
    for (var attempt = 0; attempt < 100 && save.evaluate().isEmpty; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump();
    }
  });
  expect(save, findsOneWidget);
  await tester.ensureVisible(save);
  await tester.tap(save);
  await tester.pumpAndSettle();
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
        tripId: _tripId,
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

  await _select<String>(tester, 'Категория', 'Еда');
  await _select<String>(tester, 'Плательщик', 'Максим');
  for (final name in ['Вера', 'Анна', 'Ира']) {
    final checkbox = find.widgetWithText(CheckboxListTile, name);
    await tester.ensureVisible(checkbox);
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
  }
}

Future<void> _enterField(WidgetTester tester, String label, String text) async {
  final field = find.widgetWithText(TextFormField, label);
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.enterText(field, text);
  await tester.pumpAndSettle();
}

Future<void> _select<T>(WidgetTester tester, String label, String value) async {
  final dropdown = find.widgetWithText(DropdownButtonFormField<T>, label);
  await tester.ensureVisible(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(dropdown);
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
