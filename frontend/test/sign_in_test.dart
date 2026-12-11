import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:t_travels/app/travel_app.dart';

import 'auth_test_support.dart';

const _trip = {
  'id': 'aa86b235-3188-4b2c-9262-532a979ed4b1',
  'name': 'Поездка на Байкал',
  'destination': 'Иркутск',
  'start_date': '2027-01-17',
  'end_date': '2027-01-19',
  'budget': 5000000,
  'currency': 'RUB',
  'version': 1,
  'role': 'owner',
};

void main() {
  for (final width in [360.0, 390.0]) {
    testWidgets('Sign-in supports input and scrolling at $width px', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 740);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);

      final session = testSession(
        (request) => throw StateError('Unexpected request'),
      );
      addTearDown(session.dispose);
      await session.restore();
      await tester.pumpWidget(TravelApp(session: session));
      await tester.pumpAndSettle();

      expect(find.text('Совместные поездки'), findsOneWidget);
      final login = find.widgetWithText(TextField, 'Логин');
      final password = find.widgetWithText(TextField, 'Пароль');
      expect(login, findsOneWidget);
      expect(password, findsOneWidget);
      expect(tester.widget<TextField>(login).obscureText, isFalse);
      expect(tester.widget<TextField>(password).obscureText, isTrue);
      expect(tester.widget<TextField>(password).enableSuggestions, isFalse);
      final loginInput = find.descendant(
        of: login,
        matching: find.byType(EditableText),
      );
      final passwordInput = find.descendant(
        of: password,
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(loginInput).controller.text, isEmpty);
      expect(
        tester.widget<EditableText>(passwordInput).controller.text,
        isEmpty,
      );

      await tester.enterText(login, 'traveller@example.org');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(passwordInput).focusNode.hasFocus,
        isTrue,
      );
      await tester.enterText(password, 'test-password');
      tester.view.viewInsets = const FakeViewPadding(bottom: 360);
      await tester.pumpAndSettle();

      expect(
        tester.widget<EditableText>(loginInput).controller.text,
        'traveller@example.org',
      );
      expect(
        tester.widget<EditableText>(passwordInput).controller.text,
        'test-password',
      );
      expect(tester.widget<EditableText>(passwordInput).obscureText, isTrue);
      final signIn = find.widgetWithText(FilledButton, 'Войти');
      final viewport = find.byType(ListView);
      final beforeScroll = tester.getTopLeft(signIn).dy;
      await tester.drag(viewport, const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(signIn).dy, lessThan(beforeScroll));
      expect(
        tester.getRect(viewport).contains(tester.getCenter(signIn)),
        isTrue,
      );
      expect(
        tester.widget<EditableText>(passwordInput).focusNode.hasFocus,
        isTrue,
      );
      expect(tester.widget<FilledButton>(signIn).enabled, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'sign-in loads trips with the session token and logout returns to sign-in',
    (tester) async {
      final calls = <(String, String)>[];
      final store = MemoryTokenStore();
      final session = testSession(store: store, (request) async {
        final call = (request.method, request.url.path);
        calls.add(call);
        expect(request.url.origin, testBaseUri.origin);
        switch (call) {
          case ('POST', '/api/v1/auth/login'):
            expect(jsonDecode(request.body), {
              'email': testUser['email'],
              'password': 'test-password',
            });
            return tokenResponse(initialTokens);
          case ('GET', '/api/v1/users/me'):
            return jsonResponse(200, testUser);
          case ('GET', '/api/v1/trips'):
            expect(
              request.headers['authorization'],
              'Bearer ${initialTokens.accessToken}',
            );
            return jsonResponse(200, [_trip]);
          case ('GET', '/api/v1/notifications'):
            return jsonResponse(200, []);
          case ('POST', '/api/v1/auth/logout'):
            return noContent();
          default:
            fail('Unexpected request: $call');
        }
      });
      addTearDown(session.dispose);
      await session.restore();
      await tester.pumpWidget(TravelApp(session: session));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);

      await tester.enterText(
        find.widgetWithText(TextField, 'Логин'),
        testUser['email']!,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Пароль'),
        'test-password',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Войти'));
      await tester.pumpAndSettle();
      expect(find.text('Мои поездки'), findsOneWidget);
      expect(find.text(_trip['name'] as String), findsOneWidget);

      await tester.tap(find.byTooltip('Аккаунт'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Выйти из аккаунта'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Войти'), findsOneWidget);
      expect(find.text(_trip['name'] as String), findsNothing);
      expect(store.tokens, isNull);
      expect(calls, [
        ('POST', '/api/v1/auth/login'),
        ('GET', '/api/v1/users/me'),
        ('GET', '/api/v1/trips'),
        ('GET', '/api/v1/notifications'),
        ('POST', '/api/v1/auth/logout'),
      ]);
    },
  );

  testWidgets('an expired session closes the open trip route', (tester) async {
    final store = MemoryTokenStore(initialTokens);
    var detailRequests = 0;
    final session = testSession(store: store, (request) async {
      final route = request.url.path;
      if (route == '/api/v1/trips/${_trip['id']}') {
        detailRequests++;
        return errorResponse(401, 'UNAUTHORIZED');
      }
      return switch (route) {
        '/api/v1/users/me' => jsonResponse(200, testUser),
        '/api/v1/trips' => jsonResponse(200, [_trip]),
        '/api/v1/notifications' => jsonResponse(200, []),
        '/api/v1/auth/refresh' => errorResponse(401, 'INVALID_REFRESH_TOKEN'),
        _ => throw StateError('Unexpected route $route'),
      };
    });
    addTearDown(session.dispose);
    await session.restore();
    await tester.pumpWidget(TravelApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_trip['name'] as String));
    await tester.pumpAndSettle();

    expect(detailRequests, 1);
    expect(find.widgetWithText(FilledButton, 'Войти'), findsOneWidget);
    expect(find.text('О поездке'), findsNothing);
  });

  testWidgets('TLS failure during restore offers retry and opens home', (
    tester,
  ) async {
    final store = MemoryTokenStore(initialTokens);
    var profileRequests = 0;
    final session = testSession(store: store, (request) async {
      expect(request.headers['authorization'], 'Bearer first-access');
      if (request.url.path == '/api/v1/trips') return jsonResponse(200, []);
      expect(request.url.path, '/api/v1/users/me');
      if (++profileRequests == 1) {
        throw const HandshakeException('Temporary TLS failure');
      }
      return jsonResponse(200, testUser);
    });
    addTearDown(session.dispose);
    await tester.pumpWidget(TravelApp(session: session));
    await session.restore();
    await tester.pumpAndSettle();
    expect(find.textContaining('Не удалось подключиться'), findsOneWidget);
    expect(store.tokens, initialTokens);
    expect(store.clears, 0);

    await tester.tap(find.widgetWithText(FilledButton, 'Повторить'));
    await tester.pumpAndSettle();
    expect(find.text('Пока нет поездок'), findsOneWidget);
    expect(find.byTooltip('Аккаунт'), findsOneWidget);
    expect(profileRequests, 2);
  });

  testWidgets(
    'Failed automatic login returns to sign-in with email and no password',
    (tester) async {
      final calls = <String>[];
      final session = testSession((request) async {
        final route = request.url.path;
        calls.add(route);
        return switch (route) {
          '/api/v1/auth/register' => jsonResponse(201, testUser),
          '/api/v1/auth/login' when calls.length == 2 => errorResponse(
            401,
            'INVALID_CREDENTIALS',
          ),
          '/api/v1/auth/login' => tokenResponse(initialTokens),
          '/api/v1/users/me' => jsonResponse(200, testUser),
          '/api/v1/trips' => jsonResponse(200, []),
          '/api/v1/auth/logout' => noContent(),
          _ => throw StateError('Unexpected route $route'),
        };
      });
      addTearDown(session.dispose);
      await session.restore();
      await tester.pumpWidget(TravelApp(session: session));
      await tester.tap(find.widgetWithText(FilledButton, 'Создать аккаунт'));
      await tester.pumpAndSettle();
      expect(find.text('Создание аккаунта'), findsOneWidget);
      expect(find.text('Выбрать фото'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Имя'), 'Рома');
      await tester.enterText(
        find.widgetWithText(TextField, 'Логин'),
        'roma@example.com',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Пароль'),
        'test-password',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Зарегистрироваться'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Аккаунт создан.'), findsOneWidget);
      expect(find.textContaining('Неверный email или пароль.'), findsOneWidget);
      expect(find.text('roma@example.com'), findsOneWidget);
      final password = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Пароль'),
      );
      expect(password.controller!.text, isEmpty);

      await tester.enterText(
        find.widgetWithText(TextField, 'Пароль'),
        'retry-password',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Войти'));
      await tester.pumpAndSettle();
      expect(find.text('Пока нет поездок'), findsOneWidget);
      await tester.tap(find.byTooltip('Аккаунт'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Выйти из аккаунта'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Войти'), findsOneWidget);
      expect(calls, [
        '/api/v1/auth/register',
        '/api/v1/auth/login',
        '/api/v1/auth/login',
        '/api/v1/users/me',
        '/api/v1/trips',
        '/api/v1/auth/logout',
      ]);
    },
  );
}
