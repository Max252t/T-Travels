import 'package:flutter/material.dart';

import '../../../app/app_theme.dart';

class SignInScreen extends StatelessWidget {
  const SignInScreen({super.key});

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
                      const _CredentialField(label: 'Логин'),
                      const SizedBox(height: 10),
                      const _CredentialField(
                        label: 'Пароль',
                        obscureText: true,
                      ),
                      const SizedBox(height: 10),
                      const _SignInAction(label: 'Войти'),
                      const SizedBox(height: 10),
                      const _SignInAction(
                        label: 'Создать аккаунт',
                        secondary: true,
                      ),
                      const SizedBox(height: 10),
                      const _SignInAction(
                        label: 'Открыть демо-приглашение',
                        secondary: true,
                      ),
                    ],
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

class _CredentialField extends StatelessWidget {
  const _CredentialField({required this.label, this.obscureText = false});

  final String label;
  final bool obscureText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: fieldRadius,
        boxShadow: cardShadows,
      ),
      child: TextField(
        decoration: InputDecoration(labelText: label),
        style: theme.textTheme.bodyMedium,
        keyboardType: obscureText
            ? TextInputType.visiblePassword
            : TextInputType.emailAddress,
        textInputAction: obscureText
            ? TextInputAction.done
            : TextInputAction.next,
        obscureText: obscureText,
        autocorrect: false,
        enableSuggestions: false,
      ),
    );
  }
}

class _SignInAction extends StatelessWidget {
  const _SignInAction({required this.label, this.secondary = false});

  final String label;
  final bool secondary;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        borderRadius: buttonRadius,
        boxShadow: buttonShadows,
      ),
      child: FilledButton(
        style: secondary ? secondaryButtonStyle : null,
        onPressed: null,
        child: Text(label, textAlign: TextAlign.center),
      ),
    );
  }
}
