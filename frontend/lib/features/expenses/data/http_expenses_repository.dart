import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/expense.dart';
import '../domain/expenses_repository.dart';

class HttpExpensesRepository implements ExpensesRepository {
  HttpExpensesRepository(this._client, Uri baseUri, String tripId)
    : _tripUri =
          (baseUri.path.endsWith('/')
                  ? baseUri
                  : baseUri.replace(path: '${baseUri.path}/'))
              .resolveUri(
                Uri(pathSegments: ['api', 'v1', 'trips', tripId, '']),
              );

  final http.Client _client;
  final Uri _tripUri;

  @override
  Future<ExpensePage> listExpenses({
    required int limit,
    required int offset,
    String? revision,
  }) async {
    final page = await _readPage(
      'expenses',
      limit: limit,
      offset: offset,
      revision: revision,
    );
    return (
      expenses: page.items.map(_readExpense).toList(),
      revision: page.revision,
    );
  }

  @override
  Future<List<ExpenseMember>> listMembers() async {
    try {
      return await _readMembers();
    } on ExpenseSnapshotChanged {
      return _readMembers();
    }
  }

  Future<List<ExpenseMember>> _readMembers() async {
    const limit = 100;
    final members = <ExpenseMember>[];
    String? revision;
    while (true) {
      final page = await _readPage(
        'members',
        limit: limit,
        offset: members.length,
        revision: revision,
      );
      revision = page.revision;
      members.addAll(
        page.items.map((value) {
          final json = value as Map<String, dynamic>;
          return (id: json['user_id'] as String, name: json['name'] as String);
        }),
      );
      if (page.items.length < limit) return members;
    }
  }

  @override
  Future<Expense> createExpense(
    ExpenseInput input, {
    required String idempotencyKey,
  }) async {
    final details = input.details;
    final request = _mutation(
      'POST',
      _tripUri.resolve('expenses'),
      idempotencyKey,
      {
        'title': details.title,
        'amount': details.amountKopecks,
        'date': _dateOnly(details.date),
        'category': details.category,
        'payer_id': details.payerId,
        'split_type': input.splitType.name,
        'participants': _participants(input),
        'description': ?input.description,
      },
    );
    final response = await _send(request);
    _expectStatus(response, request.url, 201);
    return _readExpense(_decode(response));
  }

  @override
  Future<Expense> getExpense(String expenseId) async {
    final response = await _send(http.Request('GET', _expenseUri(expenseId)));
    _expectExpenseStatus(response, 200);
    return _readExpense(_decode(response));
  }

  @override
  Future<Expense> updateExpense(
    Expense previous,
    ExpenseInput input, {
    required String idempotencyKey,
  }) async {
    final saved = previous.toInput();
    final before = saved.details;
    final after = input.details;
    final splitTypeChanged = input.splitType != saved.splitType;
    final sharesChanged =
        splitTypeChanged ||
        input.shares.length != saved.shares.length ||
        input.shares.entries.any(
          (share) =>
              !saved.shares.containsKey(share.key) ||
              saved.shares[share.key] != share.value,
        );
    final patch = <String, Object?>{
      'version': previous.version,
      if (after.title != before.title) 'title': after.title,
      if (after.amountKopecks != before.amountKopecks)
        'amount': after.amountKopecks,
      if (_dateOnly(after.date) != _dateOnly(before.date))
        'date': _dateOnly(after.date),
      if (after.category != before.category) 'category': after.category,
      if (after.payerId != before.payerId) 'payer_id': after.payerId,
      if (input.description != saved.description)
        'description': input.description,
      if (splitTypeChanged) 'split_type': input.splitType.name,
      if (sharesChanged) 'participants': _participants(input),
    };
    if (patch.length == 1) return previous;
    final response = await _send(
      _mutation('PATCH', _expenseUri(previous.id), idempotencyKey, patch),
    );
    _expectExpenseStatus(response, 200);
    return _readExpense(_decode(response));
  }

  @override
  Future<void> deleteExpense(
    String expenseId, {
    required int version,
    required String idempotencyKey,
  }) async {
    final uri = _expenseUri(expenseId)
        .replace(queryParameters: {'version': '$version'});
    final response = await _send(_mutation('DELETE', uri, idempotencyKey));
    _expectExpenseStatus(response, 204);
  }

  Uri _expenseUri(String expenseId) =>
      _tripUri.resolveUri(Uri(pathSegments: ['expenses', expenseId]));

  static String _dateOnly(DateTime date) =>
      date.toIso8601String().split('T').first;

  static List<Map<String, Object?>> _participants(ExpenseInput input) => [
    for (final share in input.shares.entries)
      {
        'user_id': share.key,
        if (input.splitType == ExpenseSplitType.exact) 'amount': share.value!,
        if (input.splitType == ExpenseSplitType.percentage)
          'basis_points': share.value!,
      },
  ];

  static http.Request _mutation(
    String method,
    Uri uri,
    String key, [
    Map<String, Object?>? body,
  ]) {
    final request = http.Request(method, uri)..headers['Idempotency-Key'] = key;
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }
    return request;
  }

  static void _expectExpenseStatus(http.Response response, int expected) {
    if (response.statusCode == expected) return;
    String? code;
    String? message;
    if (response.statusCode >= 400 && response.statusCode < 500) {
      try {
        final body = _decode(response);
        if (body case {'error': final Map<String, dynamic> error}) {
          if (error['code'] case final String value) code = value;
          if (error['message'] case final String value) message = value;
        }
      } on FormatException {
        // A proxy can return an error without the API envelope.
      }
    }
    throw ExpenseRequestFailure(
      response.statusCode,
      code: code,
      message: message,
    );
  }

  Future<({List<Object?> items, String revision})> _readPage(
    String resource, {
    required int limit,
    required int offset,
    required String? revision,
  }) async {
    final uri = _tripUri
        .resolve(resource)
        .replace(
          queryParameters: {
            'limit': '$limit',
            'offset': '$offset',
            'revision': ?revision,
          },
        );
    final response = await _send(http.Request('GET', uri));
    if (response.statusCode == 409) throw const ExpenseSnapshotChanged();
    _expectStatus(response, uri, 200);
    final current = response.headers['x-snapshot-revision'];
    if (current == null || !RegExp(r'^[1-9]\d*$').hasMatch(current)) {
      throw const FormatException('Missing or invalid X-Snapshot-Revision');
    }
    if (revision != null && current != revision) {
      throw const ExpenseSnapshotChanged();
    }
    return (items: _decode(response) as List<Object?>, revision: current);
  }

  Future<http.Response> _send(http.Request request) {
    request.followRedirects = false;
    return _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 30));
  }

  static void _expectStatus(http.Response response, Uri uri, int expected) {
    if (response.statusCode != expected) {
      throw http.ClientException(
        'Unexpected status ${response.statusCode}',
        uri,
      );
    }
  }

  static Object? _decode(http.Response response) =>
      jsonDecode(utf8.decode(response.bodyBytes));

  static Expense _readExpense(Object? value) {
    final json = value as Map<String, dynamic>;
    final receipt = json['receipt'] as Map<String, dynamic>?;
    final dispute = json['dispute'] as Map<String, dynamic>?;
    final resolvedAt = dispute?['resolved_at'] as String?;
    return Expense(
      id: json['id'] as String,
      tripId: json['trip_id'] as String,
      createdBy: json['created_by'] as String,
      version: json['version'] as int,
      splitType: ExpenseSplitType.values.byName(json['split_type'] as String),
      description: json['description'] as String?,
      receipt: receipt == null
          ? null
          : (
              contentType: receipt['content_type'] as String,
              sizeBytes: receipt['size_bytes'] as int,
              updatedAt: DateTime.parse(receipt['updated_at'] as String),
            ),
      dispute: dispute == null
          ? null
          : (
              id: dispute['id'] as String,
              expenseId: dispute['expense_id'] as String,
              createdBy: dispute['created_by'] as String,
              reason: dispute['reason'] as String,
              createdAt: DateTime.parse(dispute['created_at'] as String),
              resolvedAt: resolvedAt == null
                  ? null
                  : DateTime.parse(resolvedAt),
            ),
      details: (
        title: json['title'] as String,
        amountKopecks: json['amount'] as int,
        date: DateTime.parse(json['date'] as String),
        category: json['category'] as String,
        payerId: json['payer_id'] as String,
      ),
      shares: List.unmodifiable([
        for (final share in json['participants'] as List<dynamic>)
          (
            memberId: share['user_id'] as String,
            amountKopecks: share['amount'] as int,
            basisPoints: share['basis_points'] as int?,
          ),
      ]),
    );
  }
}
