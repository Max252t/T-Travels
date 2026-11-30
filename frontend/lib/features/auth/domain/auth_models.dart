import 'dart:convert';
import 'dart:typed_data';

class AuthTokens {
  const AuthTokens({required this.accessToken, required this.refreshToken});

  factory AuthTokens.fromJson(Object? json) => switch (json) {
    {'access_token': final String access, 'refresh_token': final String refresh}
        when access.isNotEmpty && refresh.length == 43 =>
      AuthTokens(accessToken: access, refreshToken: refresh),
    _ => throw const FormatException('Invalid token pair'),
  };

  final String accessToken;
  final String refreshToken;

  Map<String, String> toJson() => {
    'access_token': accessToken,
    'refresh_token': refreshToken,
  };
}

class AuthUser {
  const AuthUser({required this.id, required this.email, required this.name});

  factory AuthUser.fromJson(Object? json) => switch (json) {
    {
      'id': final String id,
      'email': final String email,
      'name': final String name,
    } =>
      AuthUser(id: id, email: email, name: name),
    _ => throw const FormatException('Invalid user profile'),
  };

  final String id;
  final String email;
  final String name;
}

class RegistrationAvatar {
  const RegistrationAvatar({
    required this.bytes,
    required this.filename,
    required this.subtype,
  });

  static const maxBytes = 2 * 1024 * 1024;
  static const maxSide = 4096;
  static const maxPixels = 4000000;

  final Uint8List bytes;
  final String filename;
  final String subtype;
}

String? validateName(String? value) {
  final name = value?.trim() ?? '';
  if (name.isEmpty || name.runes.length > 100 || name.contains('\u0000')) {
    return 'Введите имя длиной от 1 до 100 символов';
  }
  return null;
}

String? validateEmail(String? value) {
  final email = value?.trim() ?? '';
  if (utf8.encode(email).length > 254 ||
      !RegExp(r'^[^\s@<>\x00]+@[^\s@<>\x00]+$').hasMatch(email)) {
    return 'Введите корректный email';
  }
  return null;
}

String? validatePassword(String? value) {
  final length = value?.runes.length ?? 0;
  if (length < 8 || length > 128) {
    return 'Введите пароль длиной от 8 до 128 символов';
  }
  return null;
}
