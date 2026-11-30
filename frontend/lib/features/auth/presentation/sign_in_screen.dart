import 'package:flutter/material.dart';

import '../../../app/app_theme.dart';
import '../application/auth_session.dart';
import '../domain/auth_failure.dart';
import '../domain/auth_models.dart';
import 'auth_error_message.dart';
import 'auth_form_widgets.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({
    super.key,
    required this.session,
    required this.onRegister,
    this.initialEmail = '',
    this.notice,
  });

  final AuthSession session;
  final ValueChanged<String> onRegister;
  final String initialEmail;
  final String? notice;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.signIn(_email.text, _password.text);
    } on AuthFailure catch (error) {
      if (mounted) setState(() => _error = authErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    'Совместные поездки',
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                Expanded(
                  child: Form(
                    key: _form,
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surface,
                            borderRadius: cardRadius,
                            boxShadow: cardShadows,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 8,
                              children: [
                                Text(
                                  'ВМЕСТЕ В ДОРОГЕ',
                                  style: theme.textTheme.labelMedium,
                                ),
                                Text(
                                  'Т-Путешествия',
                                  style: theme.textTheme.displaySmall,
                                ),
                                Text(
                                  'Планируйте дни, делите расходы и сверяйте баланс поездки',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text('Войти', style: theme.textTheme.titleMedium),
                        const SizedBox(height: 10),
                        AuthField(
                          label: 'Логин',
                          controller: _email,
                          validator: validateEmail,
                          keyboardType: TextInputType.emailAddress,
                          enabled: !_busy,
                        ),
                        const SizedBox(height: 10),
                        AuthField(
                          label: 'Пароль',
                          controller: _password,
                          validator: validatePassword,
                          keyboardType: TextInputType.visiblePassword,
                          textInputAction: TextInputAction.done,
                          obscureText: true,
                          enabled: !_busy,
                          onSubmitted: _submit,
                        ),
                        if ((_error ?? widget.notice)
                            case final String message) ...[
                          const SizedBox(height: 10),
                          AuthErrorText(message),
                        ],
                        const SizedBox(height: 10),
                        AuthButton(
                          label: _busy ? 'Входим…' : 'Войти',
                          onPressed: _busy ? null : _submit,
                        ),
                        const SizedBox(height: 10),
                        AuthButton(
                          label: 'Создать аккаунт',
                          secondary: true,
                          onPressed: _busy
                              ? null
                              : () => widget.onRegister(_email.text),
                        ),
                        const SizedBox(height: 10),
                        const AuthButton(
                          label: 'Открыть демо-приглашение',
                          secondary: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
