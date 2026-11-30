import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:t_travels/main.dart' as app;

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

      app.main();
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
      expect(
        tester
            .widgetList<FilledButton>(find.byType(FilledButton))
            .every((button) => !button.enabled),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
