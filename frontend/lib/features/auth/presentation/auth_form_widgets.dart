import 'package:flutter/material.dart';

import '../../../app/app_theme.dart';

class AuthField extends StatelessWidget {
  const AuthField({
    super.key,
    required this.label,
    required this.controller,
    required this.validator,
    required this.keyboardType,
    this.obscureText = false,
    this.enabled = true,
    this.onSubmitted,
    this.textInputAction = TextInputAction.next,
  });

  final String label;
  final TextEditingController controller;
  final FormFieldValidator<String> validator;
  final TextInputType keyboardType;
  final bool obscureText;
  final bool enabled;
  final VoidCallback? onSubmitted;
  final TextInputAction textInputAction;

  @override
  Widget build(BuildContext context) => AuthFieldSurface(
    child: TextFormField(
      controller: controller,
      validator: validator,
      enabled: enabled,
      decoration: InputDecoration(labelText: label),
      style: Theme.of(context).textTheme.bodyMedium,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      obscureText: obscureText,
      autocorrect: false,
      enableSuggestions: false,
      onFieldSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
    ),
  );
}

class AuthFieldSurface extends StatelessWidget {
  const AuthFieldSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: fieldRadius,
      boxShadow: cardShadows,
    ),
    child: child,
  );
}

class AuthButton extends StatelessWidget {
  const AuthButton({
    super.key,
    required this.label,
    this.onPressed,
    this.secondary = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool secondary;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      borderRadius: buttonRadius,
      boxShadow: buttonShadows,
    ),
    child: FilledButton(
      style: secondary ? secondaryButtonStyle : null,
      onPressed: onPressed,
      child: Text(label, textAlign: TextAlign.center),
    ),
  );
}

class AuthErrorText extends StatelessWidget {
  const AuthErrorText(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}
