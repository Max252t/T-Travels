import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:t_travels/app/app_theme.dart';
import 'package:t_travels/features/disputes/data/http_disputes_repository.dart';
import 'package:t_travels/features/disputes/presentation/expense_dispute_screen.dart';

import '../../auth_test_support.dart';

const _path = '/api/v1/trips/trip/expenses/expense';
const _authorId = 'misha';
const _otherId = 'anya';
const _reason = 'Я не участвовал в обеде';
const _dispute = {
  'id': 'dispute',
  'expense_id': 'expense',
  'created_by': _authorId,
  'reason': _reason,
  'created_at': '2026-12-01T10:00:00Z',
  'resolved_at': null,
};
final _closed = {..._dispute, 'resolved_at': '2026-12-01T10:15:00Z'};

void main() {
  testWidgets('validates, opens, then closes the dispute as its author', (
    tester,
  ) async {
    var open = false;
    var reads = 0;
    final keys = <String>[];
    await _pump(tester, _authorId, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', _path):
          reads++;
          return _expenseResponse(
            open: open,
            mishaShare: reads >= 3 ? 140000 : 120000,
          );
        case ('POST', '$_path/dispute'):
          keys.add(request.headers['idempotency-key']!);
          expect(jsonDecode(request.body), {'reason': _reason});
          open = true;
          return jsonResponse(201, _dispute);
        case ('POST', '$_path/dispute/resolve'):
          keys.add(request.headers['idempotency-key']!);
          expect(jsonDecode(request.body), {'dispute_id': 'dispute'});
          open = false;
          return jsonResponse(200, _closed);
        default:
          fail('Unexpected request: ${request.url}');
      }
    });

    expect(find.text('Текущие доли действуют'), findsOneWidget);
    expect(find.text('Исходные доли'), findsOneWidget);
    await _tap(tester, 'Открыть спор');
    expect(find.text('Введите причину от 1 до 1000 символов'), findsOneWidget);
    expect(keys, isEmpty);

    await tester.enterText(find.byType(TextFormField), ' $_reason ');
    await _tap(tester, 'Открыть спор');
    expect(find.text('Расход оспорен'), findsOneWidget);
    expect(find.text('Миша: «$_reason»'), findsOneWidget);
    expect(find.text('ПОДТВЕРЖДЁННЫЕ ДОЛИ'), findsOneWidget);

    await _tap(tester, 'Принять решение');
    expect(find.text('Решение по спору'), findsOneWidget);
    expect(find.text('После закрытия спора доли сохранятся.'), findsOneWidget);
    expect(find.text('2\u00a0600\u00a0₽'), findsOneWidget);
    expect(find.textContaining('Миша · 1\u00a0400\u00a0₽'), findsOneWidget);
    expect(find.textContaining('Миша · 1\u00a0200\u00a0₽'), findsNothing);
    await _tap(tester, 'Закрыть спор');
    expect(find.text('Спор закрыт'), findsOneWidget);
    expect(find.text('Миша: «$_reason»'), findsOneWidget);
    expect(find.text('Принять решение'), findsNothing);
    expect(keys.toSet(), hasLength(2));
    expect(find.text('2\u00a0600\u00a0₽'), findsOneWidget);
    expect(reads, 4);
  });

  testWidgets(
    'another member sees the author and reason without close action',
    (tester) async {
      await _pump(tester, _otherId, (request) async {
        expect((request.method, request.url.path), ('GET', _path));
        return _expenseResponse(open: true);
      });

      expect(find.text('Расход оспорен'), findsOneWidget);
      expect(find.text('Миша: «$_reason»'), findsOneWidget);
      expect(find.text('Принять решение'), findsNothing);
      expect(find.text('Закрыть спор'), findsNothing);
    },
  );

  testWidgets('keeps the original resolution request after a failed send', (
    tester,
  ) async {
    final writes = <({String? key, String body})>[];
    var open = true;
    await _pump(tester, _authorId, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', _path):
          return _expenseResponse(open: open);
        case ('POST', '$_path/dispute/resolve'):
          writes.add((
            key: request.headers['idempotency-key'],
            body: request.body,
          ));
          if (writes.length == 1) return errorResponse(500, 'INTERNAL_ERROR');
          open = false;
          return errorResponse(404, 'DISPUTE_NOT_FOUND');
        default:
          fail('Unexpected request: ${request.url}');
      }
    });

    await _tap(tester, 'Принять решение');
    await _tap(tester, 'Закрыть спор');
    expect(
      find.text('Не удалось отправить запрос. Повторите попытку.'),
      findsOneWidget,
    );
    await _tap(tester, 'Закрыть спор');
    expect(writes, hasLength(2));
    expect(writes.first.key, isNotNull);
    expect(writes.first, writes.last);
    expect(find.text('Спор закрыт'), findsOneWidget);
    expect(find.text('Миша: «$_reason»'), findsOneWidget);
  });

  testWidgets('retries only GET after an open conflict and a failed refresh', (
    tester,
  ) async {
    var posts = 0;
    var reads = 0;
    await _pump(tester, _authorId, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', _path):
          if (++reads == 2) return errorResponse(500, 'INTERNAL_ERROR');
          return _expenseResponse();
        case ('POST', '$_path/dispute'):
          expect(++posts, 1);
          return errorResponse(409, 'EXPENSE_DISPUTE_OPEN');
        default:
          fail('Unexpected request: ${request.url}');
      }
    });

    await tester.enterText(find.byType(TextFormField), _reason);
    await _tap(tester, 'Открыть спор');
    expect(
      find.text('Не удалось обновить расход. Повторите загрузку.'),
      findsOneWidget,
    );
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField)).enabled,
      isFalse,
    );
    await _tap(tester, 'Повторить загрузку');
    expect(find.text('Сейчас у расхода нет открытого спора.'), findsOneWidget);
    expect(posts, 1);
    expect(reads, 3);
  });
}

http.Response _expenseResponse({bool open = false, int mishaShare = 120000}) =>
    jsonResponse(200, {
      'title': 'Обед в Казани',
      'amount': mishaShare + 120000,
      'participants': [
        {'user_id': _authorId, 'amount': mishaShare},
        {'user_id': _otherId, 'amount': 120000},
      ],
      if (open) 'dispute': _dispute,
    });

Future<void> _pump(
  WidgetTester tester,
  String userId,
  MockClientHandler handle,
) async {
  final client = MockClient(handle);
  addTearDown(client.close);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: ExpenseDisputeScreen(
        repository: HttpDisputesRepository(
          client,
          testBaseUri,
          tripId: 'trip',
          expenseId: 'expense',
        ),
        currentUserId: userId,
        memberNames: const {'misha': 'Миша', 'anya': 'Аня'},
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final button = find.widgetWithText(FilledButton, label);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}
