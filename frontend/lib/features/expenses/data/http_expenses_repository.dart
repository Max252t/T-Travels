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
    final request = http.Request('POST', _tripUri.resolve('expenses'))
      ..headers['Content-Type'] = 'application/json; charset=utf-8'
      ..headers['Idempotency-Key'] = idempotencyKey
      ..body = jsonEncode({
        'title': details.title,
        'amount': details.amountKopecks,
        'date': details.date.toIso8601String().split('T').first,
        'category': details.category,
        'payer_id': details.payerId,
        'split_type': input.splitType.name,
        'participants': [
          for (final share in input.shares.entries)
            {
              'user_id': share.key,
              if (input.splitType == ExpenseSplitType.exact)
                'amount': share.value!,
              if (input.splitType == ExpenseSplitType.percentage)
                'basis_points': share.value!,
            },
        ],
      });
    final response = await _send(request);
    _expectStatus(response, request.url, 201);
    return _readExpense(_decode(response));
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
    return Expense(
      id: json['id'] as String,
      details: (
        title: json['title'] as String,
        amountKopecks: json['amount'] as int,
        date: DateTime.parse(json['date'] as String),
        category: json['category'] as String,
        payerId: json['payer_id'] as String,
      ),
      shares: [
        for (final share in json['participants'] as List<dynamic>)
          (
            memberId: share['user_id'] as String,
            amountKopecks: share['amount'] as int,
          ),
      ],
    );
  }
}
