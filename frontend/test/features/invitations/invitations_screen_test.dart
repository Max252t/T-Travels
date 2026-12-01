import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:t_travels/app/main_tab.dart';
import 'package:t_travels/app/travel_app.dart';
import 'package:t_travels/features/invitations/presentation/invitation_qr_code.dart';

import '../../auth_test_support.dart';
import 'invitation_test_camera.dart';

const _trips = '/api/v1/trips';
const _tripId = '68bed285-c329-4da0-b4a9-6c5990018ac9';
const _tripPath = '$_trips/$_tripId';
const _invite = '$_tripPath/invitations';
const _join = '$_trips/join';
const _name = 'Три дня в Казани';
const _code = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
const _participant = {
  'id': '6c120458-a6fd-411a-b3ad-bf92ab770c87',
  'email': 'anna@example.com',
  'name': 'Анна',
};
const _otherCode = 'BCDEFGHIJKLMNOPQRSTUVWXYZ2';
final _uuid = RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$');

void main() {
  testWidgets(
    'A second account scans the copied invitation and confirms join',
    (tester) async {
      final camera = InvitationTestCamera();
      String? copied;
      _mockClipboard((call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      await _openApp(
        tester,
        (request) async => switch ((request.method, request.url.path)) {
          ('GET', _trips) => jsonResponse(200, [_trip(role: 'owner')]),
          ('GET', _tripPath) => jsonResponse(200, _trip(role: 'owner')),
          ('GET', '/api/v1/notifications') => jsonResponse(200, []),
          ('POST', _invite) => jsonResponse(201, {
            'id': 'e2155c4b-5201-4640-ad66-86902bc8bdab',
            'code': _code,
            'expires_at': '2027-01-19T15:00:00Z',
          }),
          _ => fail('Unexpected organizer request ${request.url}'),
        },
      );
      await _tap(tester, find.text(_name));
      await _tap(tester, find.text('Пригласить по коду'));
      final qr = tester.widget<InvitationQrCode>(find.byType(InvitationQrCode));
      await _tap(tester, find.text('Скопировать код'));
      expect(qr.code, copied);
      expect(copied, _code);
      await tester.pumpWidget(const SizedBox.shrink());

      final submitted = <String>[];
      await _openApp(tester, (request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', _trips):
            return jsonResponse(200, [if (submitted.isNotEmpty) _trip()]);
          case ('GET', '/api/v1/notifications'):
            return jsonResponse(200, []);
          case ('POST', _join):
            _operationKey(request);
            final body = jsonDecode(utf8.decode(request.bodyBytes)) as Map;
            submitted.add(body['code'] as String);
            return jsonResponse(200, _trip());
          default:
            fail('Unexpected participant request ${request.url}');
        }
      }, participant: true);
      expect(find.text('Анна'), findsOneWidget);
      await _tap(tester, find.text('Вступить по коду'));
      await _tap(tester, find.text('Сканировать QR-код'));
      await _tap(tester, find.text('Что можно сканировать?'));
      expect(find.text('QR-код приглашения в поездку'), findsOneWidget);
      await _tap(tester, find.text('Понятно'));
      camera.detect(const [
        Barcode(format: BarcodeFormat.qrCode, rawValue: 'INVALID'),
      ]);
      await tester.pumpAndSettle();
      expect(find.textContaining('Это не QR-код приглашения'), findsOneWidget);
      expect(submitted, isEmpty);

      camera.detect([Barcode(format: BarcodeFormat.qrCode, rawValue: qr.code)]);
      await tester.pumpAndSettle();
      expect(find.text('QR-сканер'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        copied,
      );
      expect(submitted, isEmpty);
      await _tap(tester, find.widgetWithText(FilledButton, 'Вступить'));
      expect(submitted, [copied]);
      expect(find.text(_name), findsOneWidget);
    },
  );

  testWidgets('Camera permission denial allows manual entry', (tester) async {
    InvitationTestCamera(error: MobileScannerErrorCode.permissionDenied);
    await _openApp(
      tester,
      (request) async => switch (request.url.path) {
        _trips || '/api/v1/notifications' => jsonResponse(200, []),
        _ => fail('Unexpected request ${request.url}'),
      },
      participant: true,
    );
    await _tap(tester, find.text('Вступить по коду'));
    await tester.enterText(find.byType(TextField), _otherCode);
    await _tap(tester, find.text('Сканировать QR-код'));
    expect(find.textContaining('Нет доступа к камере'), findsOneWidget);
    await _tap(tester, find.text('Ввести код'));
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, _otherCode);
    expect(field.focusNode!.hasFocus, isTrue);
  });

  testWidgets('Organizer recovers the same code and copies it twice', (
    tester,
  ) async {
    final copies = <String>[];
    _mockClipboard((call) async {
      if (call.method == 'Clipboard.setData') {
        copies.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    final keys = <String>[];
    final invitationsByKey = <String, Map<String, String>>{};
    await _openApp(tester, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', _trips):
          return jsonResponse(200, [_trip(role: 'owner')]);
        case ('GET', _tripPath):
          return jsonResponse(200, _trip(role: 'owner'));
        case ('GET', '/api/v1/notifications'):
          return jsonResponse(200, []);
        case ('POST', _invite):
          final key = _operationKey(request);
          keys.add(key);
          expect(request.bodyBytes, isEmpty);
          final invitation = invitationsByKey.putIfAbsent(
            key,
            () => {
              'id': 'e2155c4b-5201-4640-ad66-86902bc8bdab',
              'code': _code,
              'expires_at': '2027-01-19T15:00:00Z',
            },
          );
          if (keys.length == 1) throw http.ClientException('response lost');
          return jsonResponse(201, invitation);
        default:
          fail('Unexpected request ${request.method} ${request.url}');
      }
    });
    await _tap(tester, find.text(_name));
    await _tap(tester, find.widgetWithText(FilledButton, 'Пригласить по коду'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Повторить'));

    expect(find.text(_code), findsOneWidget);
    final copy = find.widgetWithText(FilledButton, 'Скопировать код');
    await _tap(tester, copy);
    await _tap(tester, copy);
    expect(find.text('Код скопирован'), findsOneWidget);
    expect(copies, [_code, _code]);
    expect(keys, [keys.first, keys.first]);
    expect(invitationsByKey, hasLength(1));
  });

  testWidgets('Pasted code joins from an empty list after a lost response', (
    tester,
  ) async {
    _mockClipboard(
      (call) async => switch (call.method) {
        'Clipboard.getData' => {'text': ' ${_code.toLowerCase()}\n'},
        _ => null,
      },
    );
    final keys = <String>[];
    final bodies = <String>[];
    final membership = <String, Map<String, Object>>{};
    var listReads = 0;
    await _openApp(tester, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', _trips):
          listReads++;
          return jsonResponse(200, [
            if (membership.isNotEmpty)
              {
                ..._trip(),
                'id': 'aa86b235-3188-4b2c-9262-532a979ed4b1',
                'name': 'Другая поездка',
              },
            ...membership.values,
          ]);
        case ('POST', _join):
          final key = _operationKey(request);
          keys.add(key);
          expect(
            request.headers['content-type'],
            startsWith('application/json'),
          );
          bodies.add(utf8.decode(request.bodyBytes));
          expect(jsonDecode(bodies.last), {'code': _code});
          final trip = membership.putIfAbsent(key, _trip);
          if (keys.length == 1) throw http.ClientException('response lost');
          return jsonResponse(200, trip);
        case ('GET', _tripPath):
          return jsonResponse(200, _trip());
        case ('GET', '/api/v1/notifications'):
          return jsonResponse(200, []);
        case (
          'GET',
          '$_tripPath/members' ||
              '$_tripPath/expenses' ||
              '$_tripPath/balances' ||
              '$_tripPath/settlements',
        ):
          final response = jsonResponse(200, []);
          return http.Response.bytes(
            response.bodyBytes,
            200,
            headers: {...response.headers, 'x-snapshot-revision': '1'},
          );
        case ('GET', '$_tripPath/settlements/suggestions'):
          return jsonResponse(200, {
            'transfers': [],
            'revision': 1,
            'optimal': true,
            'has_open_disputes': false,
          });
        default:
          fail('Unexpected request ${request.method} ${request.url}');
      }
    }, participant: true);
    expect(find.text('Анна'), findsOneWidget);
    expect(find.text('Пока нет поездок'), findsOneWidget);
    await _tap(tester, find.text('Вступить по коду'));
    expect(find.text('Вход по приглашению'), findsOneWidget);
    await _tap(tester, find.text('Вставить'));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      _code.toLowerCase(),
    );
    final join = find.widgetWithText(FilledButton, 'Вступить');
    await _tap(tester, join);
    expect(
      find.textContaining('Проверьте подключение к интернету'),
      findsOneWidget,
    );
    expect(find.text('Мои поездки'), findsNothing);
    await _tap(tester, join);

    expect(find.text('Мои поездки'), findsOneWidget);
    expect(find.text(_name), findsOneWidget);
    expect(find.text('Пока нет поездок'), findsNothing);
    expect(keys, [keys.first, keys.first]);
    expect(bodies, [bodies.first, bodies.first]);
    expect(membership, hasLength(1));
    expect(listReads, 2);

    for (final tab in [MainTab.expenses, MainTab.debts, MainTab.history]) {
      await _tapTab(tester, tab);
      expect(
        find.descendant(
          of: find.byKey(const Key('trip-selector')),
          matching: find.text(_name),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Не удалось загрузить'), findsNothing);
    }

    await _tapTab(tester, MainTab.trips);
    await _tap(tester, find.text(_name));
    expect(find.text('Участник'), findsOneWidget);
    expect(find.text('Пригласить по коду'), findsNothing);
  });

  testWidgets(
    'A successful join refreshes the catalog after leaving the form',
    (tester) async {
      final joinResponse = Completer<http.Response>();
      var joined = false;
      var joinRequests = 0;
      var listReads = 0;
      await _openApp(tester, (request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', _trips):
            listReads++;
            return jsonResponse(200, [if (joined) _trip()]);
          case ('GET', '/api/v1/notifications'):
            return jsonResponse(200, []);
          case ('POST', _join):
            joinRequests++;
            return joinResponse.future;
          default:
            fail('Unexpected request ${request.method} ${request.url}');
        }
      }, participant: true);

      await _tap(tester, find.text('Вступить по коду'));
      await tester.enterText(find.byType(TextField), _code);
      await _tap(tester, find.widgetWithText(FilledButton, 'Вступить'));
      expect(joinRequests, 1);
      expect(find.text('Вступаем…'), findsOneWidget);

      await _tap(tester, find.byType(BackButton));
      expect(find.text('Пока нет поездок'), findsOneWidget);
      expect(listReads, 1);

      joined = true;
      joinResponse.complete(jsonResponse(200, _trip()));
      await tester.pumpAndSettle();
      expect(listReads, 2);
      expect(find.text(_name), findsOneWidget);
    },
  );

  testWidgets(
    'A late join adds the new trip and keeps the trip selected after closing the form',
    (tester) async {
      const selectedId = 'aa86b235-3188-4b2c-9262-532a979ed4b1';
      const selectedName = 'Выбранная поездка';
      final selected = {..._trip(), 'id': selectedId, 'name': selectedName};
      final initial = {
        ..._trip(),
        'id': '53f6d2e7-824e-4323-9902-c06b805021df',
        'name': 'Первая поездка',
      };
      final response = Completer<http.Response>();
      var joined = false;
      var listReads = 0;
      await _openApp(tester, (request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', _trips):
            listReads++;
            return jsonResponse(200, [if (joined) _trip(), initial, selected]);
          case ('GET', '/api/v1/notifications'):
            return jsonResponse(200, []);
          case ('POST', _join):
            return response.future;
          case ('GET', final path)
              when path.endsWith('/expenses') || path.endsWith('/members'):
            final empty = jsonResponse(200, []);
            return http.Response.bytes(
              empty.bodyBytes,
              200,
              headers: {...empty.headers, 'x-snapshot-revision': '1'},
            );
          default:
            fail('Unexpected request ${request.method} ${request.url}');
        }
      }, participant: true);

      await _tapTab(tester, MainTab.trips);
      await _tap(tester, find.widgetWithText(FilledButton, 'Вступить по коду'));
      await tester.enterText(find.byType(TextField), _code);
      await _tap(tester, find.widgetWithText(FilledButton, 'Вступить'));
      expect(find.text('Вступаем…'), findsOneWidget);
      await _tap(tester, find.byType(BackButton));

      final selector = find.byKey(const Key('trip-selector'));
      await _tapTab(tester, MainTab.expenses);
      await _tap(tester, selector);
      await _tap(tester, find.widgetWithText(ListTile, selectedName));
      final selectedInHeader = find.descendant(
        of: selector,
        matching: find.text(selectedName),
      );
      expect(selectedInHeader, findsOneWidget);

      joined = true;
      response.complete(jsonResponse(200, _trip()));
      await tester.pumpAndSettle();
      expect(listReads, 2);
      expect(selectedInHeader, findsOneWidget);

      await _tap(tester, selector);
      final joinedTile = find.widgetWithText(ListTile, _name);
      expect(joinedTile, findsOneWidget);
      expect(tester.widget<ListTile>(joinedTile).selected, isFalse);
    },
  );

  testWidgets(
    'Invalid or expired codes keep the form open and new codes get new keys',
    (tester) async {
      final keys = <String>[];
      final codes = <String>[];
      await _openApp(tester, (request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', _trips):
            return jsonResponse(200, [_trip()]);
          case ('GET', '/api/v1/notifications'):
            return jsonResponse(200, []);
          case ('POST', _join):
            keys.add(_operationKey(request));
            final body = jsonDecode(
              utf8.decode(request.bodyBytes),
            ) as Map<String, dynamic>;
            codes.add(body['code'] as String);
            return errorResponse(404, 'INVITATION_NOT_FOUND');
          default:
            fail('Unexpected request ${request.method} ${request.url}');
        }
      });

      await _tapTab(tester, MainTab.trips);
      expect(find.text('Мои поездки'), findsOneWidget);
      await _tap(tester, find.widgetWithText(FilledButton, 'Вступить по коду'));
      final code = find.byType(TextField);
      final join = find.widgetWithText(FilledButton, 'Вступить');
      await tester.enterText(code, 'ABC');
      await _tap(tester, join);
      expect(keys, isEmpty);
      expect(find.textContaining('Введите 26 символов'), findsOneWidget);

      for (final value in [_code, _otherCode]) {
        await tester.enterText(code, value);
        await _tap(tester, join);
        expect(
          find.text('Код неверный или срок его действия истёк.'),
          findsOneWidget,
        );
        expect(find.text('Приглашение не найдено'), findsOneWidget);
        expect(tester.widget<TextField>(code).controller!.text, value);
        expect(find.text('Мои поездки'), findsNothing);
        await _tap(tester, find.widgetWithText(FilledButton, 'Изменить код'));
        expect(tester.widget<TextField>(code).focusNode!.hasFocus, isTrue);
        expect(find.text('Приглашение не найдено'), findsNothing);
      }
      expect(codes, [_code, _otherCode]);
      expect(keys.toSet(), hasLength(2));
    },
  );
}

Future<void> _openApp(
  WidgetTester tester,
  MockClientHandler handle, {
  bool participant = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 740);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final tokens = participant ? rotatedTokens : initialTokens;
  final session = testSession(store: MemoryTokenStore(tokens), (request) async {
    expect(request.headers['authorization'], 'Bearer ${tokens.accessToken}');
    if (request.url.path == '/api/v1/users/me') {
      return jsonResponse(200, participant ? _participant : testUser);
    }
    if (request.method == 'GET' && request.url.path == '$_tripPath/budget') {
      return jsonResponse(200, {
        'budget': 123456,
        'spent': 0,
        'remaining': 123456,
        'currency': 'RUB',
      });
    }
    return handle(request);
  });
  addTearDown(session.dispose);
  await session.restore();
  await tester.pumpWidget(TravelApp(session: session));
  await tester.pumpAndSettle();
}

Future<void> _tapTab(WidgetTester tester, MainTab tab) => _tap(
  tester,
  find.descendant(
    of: find.byType(MainNavigation),
    matching: find.text(tab.label),
  ),
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

String _operationKey(http.Request request) {
  final key = request.headers['idempotency-key'];
  expect(key, matches(_uuid));
  return key!;
}

void _mockClipboard(Future<Object?> Function(MethodCall) callback) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, callback);
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
}

Map<String, Object> _trip({String role = 'member'}) => {
  'id': _tripId,
  'name': _name,
  'destination': 'Казань',
  'start_date': '2027-01-15',
  'end_date': '2027-01-17',
  'budget': 123456,
  'currency': 'RUB',
  'role': role,
};
