import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:t_travels/app/main_tab.dart';
import 'package:t_travels/app/travel_app.dart';

import '../../auth_test_support.dart';

const _path = '/api/v1/notifications';
const _tripId = '68bed285-c329-4da0-b4a9-6c5990018ac9';
const _tripName = 'Северный маршрут';
const _readAllRetry = 'Повторить «Прочитать все»';

void main() {
  testWidgets(
    'shows loading, retries a load failure and refreshes an empty feed',
    (tester) async {
      final first = Completer<http.Response>();
      var reads = 0;
      await _pumpHome(tester, (request) async {
        expect(request.method, 'GET');
        expect(request.url.path, _path);
        expect(request.url.queryParameters, {'limit': '20', 'offset': '0'});
        return switch (++reads) {
          1 => first.future,
          2 => jsonResponse(200, []),
          3 => jsonResponse(200, [_notification(1)]),
          _ => fail('Unexpected feed request'),
        };
      });

      await tester.tap(find.byTooltip('Уведомления'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      first.complete(http.Response('', 503));
      await tester.pumpAndSettle();
      expect(find.text('Не удалось загрузить уведомления'), findsOneWidget);
      await tester.tap(find.text('Повторить'));
      await tester.pumpAndSettle();
      expect(find.text('Пока нет уведомлений'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(reads, 3);
      expect(find.text('Добавлен расход'), findsOneWidget);
    },
  );

  testWidgets('paginates with limit and offset and retries the failed page', (
    tester,
  ) async {
    final queries = <Map<String, String>>[];
    await _pumpHome(tester, (request) async {
      expect(request.method, 'GET');
      expect(request.url.path, _path);
      queries.add(request.url.queryParameters);
      return switch (queries.length) {
        1 => jsonResponse(200, List.generate(20, _notification)),
        2 => http.Response('', 503),
        3 => jsonResponse(200, [
          _notification(20, event: 'settlement_completed', read: true),
        ]),
        _ => fail('Unexpected feed request'),
      };
    });
    await _openFeed(tester);
    expect(find.textContaining(_tripName), findsWidgets);
    expect(find.textContaining(testUser['name']!), findsWidgets);
    final firstSubtitle = find.textContaining('Новое').first;
    final localizations = MaterialLocalizations.of(
      tester.element(firstSubtitle),
    );
    final created = DateTime.parse(_createdAt).toLocal();
    expect(
      find.textContaining(localizations.formatShortDate(created)),
      findsWidgets,
    );

    await tester.scrollUntilVisible(
      find.text('Загрузить ещё').hitTestable(),
      500,
    );
    await tester.tap(find.text('Загрузить ещё'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Повторить').hitTestable(), 200);
    expect(
      find.text('Не удалось загрузить следующие уведомления'),
      findsOneWidget,
    );
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Долг погашен').hitTestable(),
      200,
    );
    expect(find.textContaining('Прочитано'), findsOneWidget);
    expect(find.text('Загрузить ещё'), findsNothing);
    expect(queries, [
      {'limit': '20', 'offset': '0'},
      {'limit': '20', 'offset': '20'},
      {'limit': '20', 'offset': '20'},
    ]);
  });

  testWidgets('retries a single PATCH and refreshes its read state from API', (
    tester,
  ) async {
    final requests = <String>[];
    var patches = 0;
    await _pumpHome(tester, (request) async {
      requests.add('${request.method} ${request.url.path}');
      switch ((request.method, request.url.path)) {
        case ('GET', _path):
          return jsonResponse(200, [_notification(2, read: patches == 2)]);
        case ('PATCH', '$_path/notice-2/read'):
          expect(request.bodyBytes, isEmpty);
          if (++patches == 1) throw http.ClientException('connection lost');
          return noContent();
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    });
    await _openFeed(tester);
    await tester.tap(find.text('Отметить прочитанным'));
    await tester.pumpAndSettle();
    expect(
      find.text('Не удалось отметить уведомление прочитанным'),
      findsOneWidget,
    );

    await tester.tap(find.text('Повторить отметку'));
    await tester.pumpAndSettle();
    expect(requests, [
      'GET $_path',
      'PATCH $_path/notice-2/read',
      'PATCH $_path/notice-2/read',
      'GET $_path',
    ]);
    expect(find.textContaining('Прочитано'), findsOneWidget);
    expect(find.text('Отметить прочитанным'), findsNothing);
  });

  testWidgets('replays one PATCH after refreshing an expired access token', (
    tester,
  ) async {
    var renewed = false;
    final requests = <String>[];
    await _pumpHome(
      tester,
      (request) async {
        requests.add('${request.method} ${request.url.path}');
        switch ((request.method, request.url.path)) {
          case ('GET', _path):
            return jsonResponse(200, [_notification(2, read: renewed)]);
          case ('PATCH', '$_path/notice-2/read'):
            expect(request.bodyBytes, isEmpty);
            return renewed
                ? noContent()
                : errorResponse(401, 'INVALID_ACCESS_TOKEN');
          case ('POST', '/api/v1/auth/refresh'):
            expect(renewed, isFalse);
            renewed = true;
            return tokenResponse(rotatedTokens);
          default:
            fail('Unexpected request: ${request.method} ${request.url}');
        }
      },
      accessToken: () =>
          renewed ? rotatedTokens.accessToken : initialTokens.accessToken,
    );

    await _openFeed(tester);
    await tester.tap(find.text('Отметить прочитанным'));
    await tester.pumpAndSettle();
    expect(requests, [
      'GET $_path',
      'PATCH $_path/notice-2/read',
      'POST /api/v1/auth/refresh',
      'PATCH $_path/notice-2/read',
      'GET $_path',
    ]);
    expect(find.textContaining('Прочитано'), findsOneWidget);
    expect(find.text('Повторить отметку'), findsNothing);
  });

  testWidgets('marking a notice keeps it visible on the loaded second page', (
    tester,
  ) async {
    var marked = false;
    final offsets = <String?>[];
    await _pumpHome(tester, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', _path):
          final offset = request.url.queryParameters['offset'];
          offsets.add(offset);
          expect(request.url.queryParameters['limit'], '20');
          return switch (offset) {
            '0' => jsonResponse(200, [
              _notification(0, event: 'expense_updated', read: true),
              for (var index = 1; index < 20; index++)
                _notification(index, read: true),
            ]),
            '20' => jsonResponse(200, [
              _notification(20, event: 'settlement_completed', read: marked),
            ]),
            _ => fail('Unexpected offset: $offset'),
          };
        case ('PATCH', '$_path/notice-20/read'):
          expect(marked, isFalse);
          marked = true;
          return noContent();
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    });

    await _openFeed(tester);
    await tester.scrollUntilVisible(
      find.text('Загрузить ещё').hitTestable(),
      500,
    );
    await tester.tap(find.text('Загрузить ещё'));
    await tester.pumpAndSettle();
    final action = find.text('Отметить прочитанным');
    await tester.scrollUntilVisible(action.hitTestable(), 200);
    await tester.tap(action);
    await tester.pumpAndSettle();

    expect(marked, isTrue);
    expect(offsets, ['0', '20', '0', '20']);
    final card = find.byKey(const ValueKey('notice-20'));
    expect(find.text('Долг погашен').hitTestable(), findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.textContaining('Прочитано')),
      findsOneWidget,
    );
    expect(action, findsNothing);
    await tester.scrollUntilVisible(
      find.text('Изменён расход').hitTestable(),
      -500,
    );
    expect(find.text('Изменён расход').hitTestable(), findsOneWidget);
  });

  testWidgets('read-all reuses its key after a lost response and reopening', (
    tester,
  ) async {
    final keys = <String>[];
    var reads = 0;
    var alreadyRead = false;
    var newNotice = false;
    await _pumpHome(tester, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', _path):
          reads++;
          return jsonResponse(200, [
            if (newNotice) _notification(2, read: keys.length == 3),
            _notification(1, read: alreadyRead),
          ]);
        case ('POST', '$_path/read-all'):
          expect(request.bodyBytes, isEmpty);
          final key = request.headers['idempotency-key'];
          expect(key, matches(RegExp(r'^[0-9a-f-]{36}$')));
          keys.add(key!);
          alreadyRead = true;
          if (keys.length == 1) throw http.ClientException('response lost');
          return noContent();
        default:
          fail('Unexpected request: ${request.method} ${request.url}');
      }
    });
    await _openFeed(tester);
    await tester.tap(find.text('Прочитать все'));
    await tester.pumpAndSettle();
    expect(find.text(_readAllRetry), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await _openFeed(tester);
    expect(find.textContaining('Прочитано'), findsOneWidget);
    await tester.tap(find.text(_readAllRetry));
    await tester.pumpAndSettle();
    expect(keys, [keys.first, keys.first]);
    expect(reads, 3);
    expect(find.text(_readAllRetry), findsNothing);

    newNotice = true;
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Прочитать все'));
    await tester.pumpAndSettle();
    expect(keys, hasLength(3));
    expect(keys.last, isNot(keys.first));
    expect(reads, 5);
  });
}

Future<void> _pumpHome(
  WidgetTester tester,
  Future<http.Response> Function(http.Request) handleFeed, {
  String Function()? accessToken,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  var homePreview = true;
  final session = testSession(store: MemoryTokenStore(initialTokens), (
    request,
  ) async {
    expect(request.url.origin, testBaseUri.origin);
    if (request.url.path != '/api/v1/auth/refresh') {
      expect(
        request.headers['authorization'],
        'Bearer ${accessToken?.call() ?? initialTokens.accessToken}',
      );
    }
    switch (request.url.path) {
      case '/api/v1/users/me':
        return jsonResponse(200, testUser);
      case '/api/v1/trips':
        return jsonResponse(200, [
          {
            'id': _tripId,
            'name': _tripName,
            'destination': 'Сортавала',
            'start_date': '2027-03-01',
            'end_date': '2027-03-04',
            'budget': 100000,
            'currency': 'RUB',
            'version': 1,
            'role': 'owner',
          },
        ]);
      default:
        if (homePreview && request.url.path == _path) {
          homePreview = false;
          return jsonResponse(200, []);
        }
        return handleFeed(request);
    }
  });
  addTearDown(session.dispose);
  await session.restore();
  await tester.pumpWidget(TravelApp(session: session));
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byType(MainNavigation),
      matching: find.text('Поездки'),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openFeed(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Уведомления'));
  await tester.pumpAndSettle();
  expect(find.text('Уведомления'), findsOneWidget);
}

const _createdAt = '2027-03-02T11:15:00Z';

Map<String, Object?> _notification(
  int index, {
  String event = 'expense_created',
  bool read = false,
}) => {
  'id': 'notice-$index',
  'trip_id': _tripId,
  'actor_id': testUser['id'],
  'event_type': event,
  'created_at': _createdAt,
  'read_at': read ? '2027-03-03T12:30:00Z' : null,
};
