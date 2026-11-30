import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/auth_api.dart';
import '../data/authenticated_client.dart';
import '../domain/auth_failure.dart';
import '../domain/auth_models.dart';
import '../domain/token_store.dart';

enum SessionPhase {
  restoring,
  signedOut,
  loadingProfile,
  signedIn,
  unavailable,
  signingOut,
  clearFailed,
}

class RegistrationLoginFailure implements Exception {
  const RegistrationLoginFailure(this.email, this.cause);

  final String email;
  final AuthFailure cause;
}

class AuthSession extends ChangeNotifier {
  AuthSession({
    required this.baseUri,
    required this._store,
    required http.Client transport,
  }) : _transport = transport,
       _api = AuthApi(baseUri, transport) {
    client = AuthenticatedClient(
      transport,
      baseUri,
      _snapshot,
      _refresh,
      _retryTokenWrite,
    );
  }

  final Uri baseUri;
  late final http.Client client;
  final TokenStore _store;
  final http.Client _transport;
  final AuthApi _api;

  SessionPhase _phase = SessionPhase.restoring;
  SessionPhase get phase => _phase;
  AuthUser? _user;
  AuthUser? get user => _user;
  AuthFailure? _failure;
  AuthFailure? get failure => _failure;

  AuthTokens? _tokens;
  bool _tokensNeedWrite = false;
  int _generation = 0;
  bool _disposed = false;
  Future<void> _storageWork = Future<void>.value();
  ({
    int generation,
    Future<AuthTokens> rotation,
    Future<SessionSnapshot?> result,
  })?
  _refreshing;

  Future<void> restore() async {
    final generation = _generation;
    _setPhase(SessionPhase.restoring);
    final AuthTokens? saved;
    try {
      saved = await _store.read();
    } on AuthFailure catch (error) {
      if (_isCurrent(generation)) _setPhase(SessionPhase.unavailable, error);
      return;
    }
    if (!_isCurrent(generation)) return;
    _tokens = saved;
    if (saved == null) {
      _setPhase(SessionPhase.signedOut);
    } else {
      await _loadProfile(generation);
    }
  }

  Future<void> retryProfile() =>
      _tokens == null ? restore() : _loadProfile(_generation);

  Future<void> registerAndSignIn({
    required String name,
    required String email,
    required String password,
    RegistrationAvatar? avatar,
  }) async {
    final generation = _generation;
    final registered = await _api.register(
      name: name.trim(),
      email: email.trim(),
      password: password,
      avatar: avatar,
    );
    if (!_isCurrent(generation)) return;
    try {
      await signIn(registered.email, password);
    } on AuthFailure catch (error) {
      throw RegistrationLoginFailure(registered.email, error);
    }
  }

  Future<void> signIn(String email, String password) async {
    final generation = ++_generation;
    final tokens = await _api.login(email.trim(), password);
    if (!_isCurrent(generation)) return;
    await _persist(generation, tokens);
    if (_isCurrent(generation)) await _loadProfile(generation);
  }

  Future<void> signOut() async {
    final tokens = _tokens;
    final flight = _refreshing;
    final rotation = flight?.generation == _generation
        ? flight?.rotation
        : null;
    await _clearLocalSession();

    // Logout targets the latest refresh token, even if rotation completed
    // after local sign-out.
    var token = tokens?.refreshToken;
    if (rotation != null) {
      try {
        token = (await rotation).refreshToken;
      } on AuthFailure {
        // The last known token can still be revoked if rotation failed.
      }
    }
    if (token == null) return;
    try {
      await _api.logout(token);
    } on AuthFailure {
      // Sign-out also works offline.
    }
  }

  Future<void> _clearLocalSession() async {
    final generation = ++_generation;
    _tokens = null;
    _tokensNeedWrite = false;
    _user = null;
    final cleared = _queueStorage(_store.clear);
    _setPhase(SessionPhase.signingOut);
    try {
      await cleared;
      if (_isCurrent(generation)) _setPhase(SessionPhase.signedOut);
    } on AuthFailure catch (error) {
      if (_isCurrent(generation)) _setPhase(SessionPhase.clearFailed, error);
    }
  }

  Future<void> _loadProfile(int generation) async {
    _setPhase(SessionPhase.loadingProfile);
    try {
      if (!_isCurrent(generation)) return;
      final user = await _api.currentUser(client);
      if (!_isCurrent(generation)) return;
      _user = user;
      _setPhase(SessionPhase.signedIn);
    } on AuthFailure catch (error) {
      if (_isCurrent(generation)) _setPhase(SessionPhase.unavailable, error);
    }
  }

  SessionSnapshot? _snapshot() {
    final tokens = _tokens;
    return tokens == null ? null : (generation: _generation, tokens: tokens);
  }

  Future<SessionSnapshot?> _refresh(SessionSnapshot rejected) async {
    final current = _snapshot();
    if (current == null || current.generation != rejected.generation) {
      return null;
    }
    if (!identical(current.tokens, rejected.tokens)) return current;

    final inProgress = _refreshing;
    if (inProgress != null && inProgress.generation == current.generation) {
      return inProgress.result;
    }

    final rotation = _api.refresh(current.tokens.refreshToken);
    final result = _finishRefresh(current.generation, rotation);
    _refreshing = (
      generation: current.generation,
      rotation: rotation,
      result: result,
    );
    try {
      return await result;
    } finally {
      if (identical(_refreshing?.result, result)) _refreshing = null;
    }
  }

  Future<SessionSnapshot?> _finishRefresh(
    int generation,
    Future<AuthTokens> rotation,
  ) async {
    final AuthTokens tokens;
    try {
      tokens = await rotation;
    } on AuthFailure catch (error) {
      if (!_isCurrent(generation)) return null;
      if (error.statusCode != 401 || error.code != 'INVALID_REFRESH_TOKEN') {
        rethrow;
      }
      await _clearLocalSession();
      return null;
    }
    try {
      await _persist(generation, tokens);
    } on AuthFailure {
      // The server has already invalidated the previous refresh token.
      if (_isCurrent(generation)) {
        _tokens = tokens;
        _tokensNeedWrite = true;
      }
      rethrow;
    }
    return _isCurrent(generation) ? _snapshot() : null;
  }

  Future<void> _persist(int generation, AuthTokens tokens) =>
      _queueStorage(() => _writeTokens(generation, tokens));

  Future<void>? _retryTokenWrite(int generation) {
    if (!_tokensNeedWrite || !_isCurrent(generation)) return null;
    return _queueStorage(() async {
      final tokens = _tokens;
      if (_tokensNeedWrite && tokens != null) {
        await _writeTokens(generation, tokens);
      }
    });
  }

  Future<void> _writeTokens(int generation, AuthTokens tokens) async {
    if (!_isCurrent(generation)) return;
    await _store.write(tokens);
    if (!_isCurrent(generation)) return;
    _tokens = tokens;
    _tokensNeedWrite = false;
  }

  Future<void> _queueStorage(Future<void> Function() write) {
    final operation = _storageWork.then((_) => write());
    _storageWork = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }

  bool _isCurrent(int generation) => !_disposed && generation == _generation;

  void _setPhase(SessionPhase phase, [AuthFailure? failure]) {
    if (_disposed) return;
    _phase = phase;
    _failure = failure;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _transport.close();
    super.dispose();
  }
}
