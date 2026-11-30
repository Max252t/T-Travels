import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/auth_failure.dart';
import '../domain/auth_models.dart';
import '../domain/token_store.dart';

class SecureTokenStore implements TokenStore {
  const SecureTokenStore([this._storage = const FlutterSecureStorage()]);

  static const _key = 'auth.tokens.v1';
  final FlutterSecureStorage _storage;

  @override
  Future<AuthTokens?> read() async {
    try {
      final value = await _storage.read(key: _key);
      return value == null ? null : AuthTokens.fromJson(jsonDecode(value));
    } on FormatException {
      throw const AuthFailure('SESSION_STORAGE');
    } on PlatformException {
      throw const AuthFailure('SESSION_STORAGE');
    }
  }

  @override
  Future<void> write(AuthTokens tokens) async {
    try {
      await _storage.write(key: _key, value: jsonEncode(tokens.toJson()));
    } on PlatformException {
      throw const AuthFailure('SESSION_STORAGE');
    }
  }

  @override
  Future<void> clear() async {
    try {
      await _storage.delete(key: _key);
    } on PlatformException {
      throw const AuthFailure('SESSION_STORAGE');
    }
  }
}
