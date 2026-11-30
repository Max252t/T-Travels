import 'package:flutter/material.dart';

const _ink = Color(0xFF1B1B1B);
const _yellow = Color(0xFFFFDD2D);
const _secondary = Color(0xFFF5F7F6);

const cardRadius = BorderRadius.all(Radius.circular(23));
const fieldRadius = BorderRadius.all(Radius.circular(20));
const buttonRadius = BorderRadius.all(Radius.circular(16));

const cardShadows = [
  BoxShadow(color: Color(0x0E171717), offset: Offset(0, 2), blurRadius: 5),
  BoxShadow(
    color: Color(0x1C171717),
    offset: Offset(0, 8),
    blurRadius: 22,
    spreadRadius: -1,
  ),
];
const buttonShadows = [
  BoxShadow(color: Color(0x0B171717), offset: Offset(0, 1), blurRadius: 3),
  BoxShadow(
    color: Color(0x13171717),
    offset: Offset(0, 4),
    blurRadius: 11,
    spreadRadius: -1,
  ),
];

final secondaryButtonStyle = FilledButton.styleFrom(
  backgroundColor: _secondary,
  disabledBackgroundColor: _secondary,
);

ThemeData buildAppTheme() {
  final theme = ThemeData(
    fontFamily: 'Inter',
    visualDensity: VisualDensity.standard,
    scaffoldBackgroundColor: Colors.white,
    colorScheme: ColorScheme.fromSeed(seedColor: _yellow).copyWith(
      primary: _yellow,
      onPrimary: _ink,
      surface: Colors.white,
      onSurface: _ink,
    ),
  );

  return theme.copyWith(
    textTheme: theme.textTheme.copyWith(
      headlineSmall: _textStyle(24, weight: FontWeight.w700),
      displaySmall: _textStyle(
        30,
        weight: FontWeight.w700,
        color: const Color(0xFF292929),
      ),
      labelMedium: _textStyle(
        12,
        weight: FontWeight.w700,
        color: const Color(0xFF343434),
      ),
      titleMedium: _textStyle(17, weight: FontWeight.w700),
      bodySmall: _textStyle(13, color: const Color(0xFF626262)),
      bodyMedium: _textStyle(14),
      labelLarge: _textStyle(14, weight: FontWeight.w700),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      border: InputBorder.none,
      focusedBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: _ink),
        borderRadius: fieldRadius,
      ),
      floatingLabelBehavior: FloatingLabelBehavior.always,
      // InputDecorator scales the floating label by 0.75 and reserves a 4 px gap.
      labelStyle: _textStyle(56 / 3, color: const Color(0xFF595C60)),
      floatingLabelStyle: _textStyle(44 / 3, color: const Color(0xFF595C60)),
      contentPadding: const EdgeInsets.all(12),
      isDense: true,
    ),
    textSelectionTheme: const TextSelectionThemeData(cursorColor: _ink),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: _yellow,
        disabledBackgroundColor: _yellow,
        foregroundColor: _ink,
        disabledForegroundColor: _ink,
        padding: const EdgeInsets.all(14),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const RoundedRectangleBorder(borderRadius: buttonRadius),
      ),
    ),
  );
}

TextStyle _textStyle(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = _ink,
}) => TextStyle(
  fontFamily: 'Inter',
  fontSize: size,
  height: 1.25,
  fontWeight: weight,
  color: color,
);
