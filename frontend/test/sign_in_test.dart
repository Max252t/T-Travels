import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:t_travels/app/travel_app.dart';

import 'auth_test_support.dart';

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

  testWidgets('TLS failure during restore offers retry and opens the profile', (
    tester,
  ) async {
    final store = MemoryTokenStore(initialTokens);
    var profileRequests = 0;
    final session = testSession(store: store, (request) async {
      expect(request.url.path, '/api/v1/users/me');
      expect(request.headers['authorization'], 'Bearer first-access');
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
    expect(find.text('Рома'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Выйти'), findsOneWidget);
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
      expect(find.text('Рома'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Выйти'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Войти'), findsOneWidget);
      expect(calls, [
        '/api/v1/auth/register',
        '/api/v1/auth/login',
        '/api/v1/auth/login',
        '/api/v1/users/me',
        '/api/v1/auth/logout',
      ]);
    },
  );
}
