import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:t_travels/features/expenses/application/expense_edit_session.dart';
import 'package:t_travels/features/expenses/data/http_expenses_repository.dart';
import 'package:t_travels/features/expenses/domain/expense.dart';
import 'package:t_travels/features/expenses/domain/expenses_repository.dart';

void main() {
  test(
    'reads expense details and preserves receipt and dispute metadata',
    () async {
      final repository = _repository((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/trips/trip-1/expenses/expense-1');
        return _expense();
      });

      final expense = await repository.getExpense('expense-1');

      expect(expense.tripId, 'trip-1');
      expect(expense.createdBy, 'author');
      expect(expense.version, 4);
      expect(expense.details.title, 'Завтрак');
      expect(expense.details.amountKopecks, 10000);
      expect(expense.details.date, DateTime(2026, 12, 1));
      expect(expense.details.category, 'food');
      expect(expense.details.payerId, 'payer');
      expect(expense.description, 'Кафе');
      expect(expense.splitType, ExpenseSplitType.percentage);
      expect(expense.shares.first, (
        memberId: 'former-member',
        amountKopecks: 2500,
        basisPoints: 2500,
      ));
      expect(expense.receipt, (
        contentType: 'image/png',
        sizeBytes: 123,
        updatedAt: DateTime.utc(2026, 12, 1),
      ));
      final dispute = expense.dispute!;
      expect(dispute.id, 'dispute-1');
      expect(dispute.expenseId, 'expense-1');
      expect(dispute.authorId, 'payer');
      expect(dispute.reason, 'Проверить сумму');
      expect(dispute.createdAt, DateTime.utc(2026, 12, 2));
      expect(dispute.isOpen, isTrue);
      expect(expense.canManage(userId: 'author', isOrganizer: false), isTrue);
      expect(expense.canManage(userId: 'payer', isOrganizer: true), isTrue);
      expect(expense.canManage(userId: 'payer', isOrganizer: false), isFalse);
    },
  );

  test(
    'text-only edit omits the former participant and can clear description',
    () async {
      final repository = _repository((request) async {
        if (request.method == 'GET') return _expense();
        expect(request.method, 'PATCH');
        expect(jsonDecode(request.body), {
          'version': 4,
          'title': 'Обед',
          'description': null,
        });
        return _expense(version: 5, title: 'Обед', description: null);
      });
      final expense = await repository.getExpense('expense-1');
      final session = ExpenseEditSession(repository, expense);

      await session.save(_edit(expense, title: 'Обед', description: null));

      expect(session.expense!.details.title, 'Обед');
      expect(session.expense!.description, isNull);
      expect(session.expense!.shares, expense.shares);
    },
  );

  test(
    'percentage edit retries with the same key and serialized body',
    () async {
      final attempts = <http.Request>[];
      final repository = _repository((request) async {
        if (request.method == 'GET' && attempts.isEmpty) {
          return _expense(participantId: 'friend');
        }
        if (request.method == 'GET') {
          return _expense(
            version: 5,
            participantId: 'friend',
            participantPoints: 3000,
          );
        }
        expect(request.method, 'PATCH');
        attempts.add(request);
        if (attempts.length == 1) throw http.ClientException('connection lost');
        return _expense(
          version: 5,
          participantId: 'friend',
          participantPoints: 3000,
        );
      });
      final expense = await repository.getExpense('expense-1');
      final session = ExpenseEditSession(repository, expense);
      final input = _edit(expense, shares: {'friend': 3000, 'payer': 7000});

      await expectLater(
        session.save(input),
        throwsA(isA<http.ClientException>()),
      );
      expect(session.canRetry, isTrue);
      expect(() => session.delete(), throwsStateError);
      await session.retry();

      expect(_key(attempts.first), isNotEmpty);
      expect(_key(attempts.last), _key(attempts.first));
      expect(attempts.last.body, attempts.first.body);
      expect(jsonDecode(attempts.last.body), {
        'version': 4,
        'participants': [
          {'user_id': 'friend', 'basis_points': 3000},
          {'user_id': 'payer', 'basis_points': 7000},
        ],
      });
      expect(session.expense!.shares.first.basisPoints, 3000);
      expect(session.canRetry, isFalse);
    },
  );

  test(
    'version conflict loads latest values and requires review before saving',
    () async {
      var reads = 0;
      final attempts = <http.Request>[];
      final repository = _repository((request) async {
        if (request.method == 'GET') {
          reads++;
          if (reads == 1) return _expense();
          if (reads == 2) {
            throw http.ClientException('connection lost during reload');
          }
          return _expense(version: 5, title: 'Поздний завтрак');
        }
        attempts.add(request);
        if (attempts.length == 1) {
          return _failure('VERSION_CONFLICT', 'Расход уже был изменён');
        }
        return _expense(version: 6, title: 'Обед');
      });
      final expense = await repository.getExpense('expense-1');
      final session = ExpenseEditSession(repository, expense);
      final draft = _edit(expense, title: 'Обед');

      await expectLater(
        session.save(draft),
        throwsA(isA<http.ClientException>()),
      );
      expect(session.conflict!.latest, isNull);
      expect(session.canRetry, isFalse);
      expect(session.acknowledgeConflict, throwsStateError);
      await session.reloadConflict();
      expect(session.conflict!.previous.details.title, 'Завтрак');
      expect(session.conflict!.attemptedEdit!.details.title, 'Обед');
      expect(session.conflict!.latest!.details.title, 'Поздний завтрак');
      expect(() => session.save(draft), throwsStateError);
      expect(attempts, hasLength(1));

      session.acknowledgeConflict();
      await session.save(_edit(session.expense!, title: 'Обед'));

      expect(jsonDecode(attempts.last.body), {'version': 5, 'title': 'Обед'});
      expect(_key(attempts.last), isNot(_key(attempts.first)));
      expect(session.conflict, isNull);
      expect(session.expense!.version, 6);
    },
  );

  test(
    'deletes with a version in the URL and reports an open dispute',
    () async {
      final attempts = <http.Request>[];
      final repository = _repository((request) async {
        if (request.method == 'GET') return _expense();
        expect(request.method, 'DELETE');
        expect(request.url.queryParameters, {'version': '4'});
        expect(request.body, isEmpty);
        attempts.add(request);
        switch (attempts.length) {
          case 1:
            return _failure(
              'EXPENSE_DISPUTE_OPEN',
              'У расхода уже есть открытый спор',
            );
          case 2:
            throw http.ClientException('connection lost');
          default:
            return http.Response('', 204);
        }
      });
      final session = ExpenseEditSession(
        repository,
        await repository.getExpense('expense-1'),
      );

      await expectLater(
        session.delete(),
        throwsA(
          isA<ExpenseRequestFailure>()
              .having((error) => error.code, 'code', 'EXPENSE_DISPUTE_OPEN')
              .having(
                (error) => error.message,
                'message',
                'У расхода уже есть открытый спор',
              ),
        ),
      );
      expect(session.expense, isNotNull);
      expect(session.canRetry, isFalse);

      await expectLater(session.delete(), throwsA(isA<http.ClientException>()));
      expect(session.canRetry, isTrue);
      await session.retry();
      expect(_key(attempts[1]), isNot(_key(attempts[0])));
      expect(_key(attempts[2]), _key(attempts[1]));
      expect(attempts[2].url, attempts[1].url);
      expect(session.expense, isNull);
    },
  );
}

ExpensesRepository _repository(
  Future<http.Response> Function(http.Request) handler,
) {
  final client = MockClient(handler);
  addTearDown(client.close);
  return HttpExpensesRepository(
    client,
    Uri.parse('https://example.test/'),
    'trip-1',
  );
}

String? _key(http.Request request) => request.headers['Idempotency-Key'];

ExpenseInput _edit(
  Expense previous, {
  String? title,
  String? description = 'Кафе',
  Map<String, int?>? shares,
}) {
  final saved = previous.toInput();
  return ExpenseInput(
    (
      title: title ?? saved.details.title,
      amountKopecks: saved.details.amountKopecks,
      date: saved.details.date,
      category: saved.details.category,
      payerId: saved.details.payerId,
    ),
    saved.splitType,
    shares ?? saved.shares,
    description: description,
  );
}

http.Response _expense({
  int version = 4,
  String title = 'Завтрак',
  String? description = 'Кафе',
  String participantId = 'former-member',
  int participantPoints = 2500,
}) => _json({
  'id': 'expense-1',
  'trip_id': 'trip-1',
  'created_by': 'author',
  'version': version,
  'title': title,
  'amount': 10000,
  'category': 'food',
  'payer_id': 'payer',
  'split_type': 'percentage',
  'date': '2026-12-01',
  'description': description,
  'participants': [
    {
      'user_id': participantId,
      'amount': participantPoints,
      'basis_points': participantPoints,
    },
    {
      'user_id': 'payer',
      'amount': 10000 - participantPoints,
      'basis_points': 10000 - participantPoints,
    },
  ],
  'receipt': {
    'content_type': 'image/png',
    'size_bytes': 123,
    'updated_at': '2026-12-01T00:00:00Z',
  },
  'dispute': {
    'id': 'dispute-1',
    'expense_id': 'expense-1',
    'created_by': 'payer',
    'reason': 'Проверить сумму',
    'created_at': '2026-12-02T00:00:00Z',
    'resolved_at': null,
  },
}, 200);

http.Response _failure(String code, String message) => _json({
  'error': {'code': code, 'message': message},
}, 409);

http.Response _json(Object body, int status) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);
