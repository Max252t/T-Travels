import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../features/auth/application/auth_session.dart';
import '../features/auth/presentation/auth_error_message.dart';
import '../features/auth/presentation/auth_form_widgets.dart';
import '../features/auth/presentation/registration_screen.dart';
import '../features/auth/presentation/sign_in_screen.dart';
import '../features/invitations/data/invitations_repository.dart';
import '../features/trips/data/http_trips_repository.dart';
import '../features/trips/presentation/trips_screen.dart';
import 'api_scope.dart';
import 'app_theme.dart';

class TravelApp extends StatelessWidget {
  const TravelApp({super.key, required this.session});

  final AuthSession session;

  @override
  Widget build(BuildContext context) => ApiScope(
    client: session.client,
    baseUri: session.baseUri,
    child: MaterialApp(
      title: 'Т-Путешествия',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('ru')],
      home: _SessionGate(session: session),
    ),
  );
}

class _SessionGate extends StatefulWidget {
  const _SessionGate({required this.session});

  final AuthSession session;

  @override
  State<_SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<_SessionGate> {
  bool _registering = false;
  String _email = '';
  String? _notice;
  late SessionPhase _phase;
  InvitationsRepository? _invitations;

  AuthSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _phase = _session.phase;
    _session.addListener(_sessionChanged);
  }

  @override
  void dispose() {
    _session.removeListener(_sessionChanged);
    super.dispose();
  }

  void _sessionChanged() {
    final phase = _session.phase;
    if (_phase == SessionPhase.signedIn && phase != SessionPhase.signedIn) {
      _invitations = null;
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    setState(() {
      _phase = phase;
      if (phase == SessionPhase.loadingProfile ||
          phase == SessionPhase.signingOut) {
        _registering = false;
        _email = '';
        _notice = null;
      }
    });
  }

  void _openRegistration(String email) => setState(() {
    _registering = true;
    _email = email;
    _notice = null;
  });

  void _backToSignIn() => setState(() => _registering = false);

  void _retrySignIn(RegistrationLoginFailure failure) => setState(() {
    _registering = false;
    _email = failure.email;
    _notice =
        'Аккаунт создан. Войдите с указанным email.\n'
        '${authErrorMessage(failure.cause)}';
  });

  Widget _tripsHome(BuildContext context) {
    final api = ApiScope.of(context);
    return TripsScreen(
      key: ValueKey(_session.user!.id),
      repository: HttpTripsRepository(api.client, api.baseUri),
      invitations: _invitations ??= InvitationsRepository(
        api.client,
        api.baseUri,
      ),
      onSignOut: _session.signOut,
    );
  }

  @override
  Widget build(BuildContext context) => switch (_phase) {
    SessionPhase.signedOut when _registering => RegistrationScreen(
      session: _session,
      initialEmail: _email,
      onBack: _backToSignIn,
      onLoginFailure: _retrySignIn,
    ),
    SessionPhase.signedOut => SignInScreen(
      session: _session,
      initialEmail: _email,
      notice: _notice,
      onRegister: _openRegistration,
    ),
    SessionPhase.signedIn => _tripsHome(context),
    SessionPhase.unavailable => _SessionPage(
      message: authErrorMessage(_session.failure!),
      action: AuthButton(label: 'Повторить', onPressed: _session.retryProfile),
      secondary: AuthButton(
        label: 'Выйти',
        onPressed: _session.signOut,
        secondary: true,
      ),
    ),
    SessionPhase.clearFailed => _SessionPage(
      message: authErrorMessage(_session.failure!),
      action: AuthButton(label: 'Повторить выход', onPressed: _session.signOut),
    ),
    SessionPhase.loadingProfile ||
    SessionPhase.restoring ||
    SessionPhase.signingOut => const Scaffold(
      body: Center(child: CircularProgressIndicator()),
    ),
  };
}

class _SessionPage extends StatelessWidget {
  const _SessionPage({
    required this.message,
    required this.action,
    this.secondary,
  });

  final String message;
  final Widget action;
  final Widget? secondary;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),
              action,
              if (secondary case final Widget button) ...[
                const SizedBox(height: 10),
                button,
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
