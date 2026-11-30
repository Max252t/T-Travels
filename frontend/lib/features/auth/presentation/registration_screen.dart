import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/app_theme.dart';
import '../application/auth_session.dart';
import '../domain/auth_failure.dart';
import '../domain/auth_models.dart';
import 'auth_error_message.dart';
import 'auth_form_widgets.dart';

class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({
    super.key,
    required this.session,
    required this.initialEmail,
    required this.onBack,
    required this.onLoginFailure,
  });

  final AuthSession session;
  final String initialEmail;
  final VoidCallback onBack;
  final ValueChanged<RegistrationLoginFailure> onLoginFailure;

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _password = TextEditingController();
  RegistrationAvatar? _avatar;
  String? _avatarError;
  String? _error;
  bool _submitting = false;
  bool _picking = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    if (_picking || _submitting) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _picking = true;
      _avatarError = null;
    });
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null || !mounted) return;
      final avatar = await _readAvatar(file);
      if (mounted) setState(() => _avatar = avatar);
    } on FormatException catch (error) {
      if (mounted) setState(() => _avatarError = error.message);
    } on Exception {
      if (mounted) setState(() => _avatarError = 'Не удалось открыть фото.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<RegistrationAvatar> _readAvatar(XFile file) async {
    const tooLarge = FormatException('Выберите фото размером до 2 МиБ.');
    if (await file.length() > RegistrationAvatar.maxBytes) throw tooLarge;
    final bytes = await file.readAsBytes();
    if (bytes.length > RegistrationAvatar.maxBytes) throw tooLarge;
    final String subtype;
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47) {
      subtype = 'png';
    } else if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      subtype = 'jpeg';
    } else {
      throw const FormatException('Выберите фото в формате JPEG или PNG.');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final ui.ImageDescriptor descriptor;
      try {
        descriptor = await ui.ImageDescriptor.encoded(buffer);
      } on Exception {
        throw const FormatException('Не удалось прочитать изображение.');
      }
      try {
        if (descriptor.width > RegistrationAvatar.maxSide ||
            descriptor.height > RegistrationAvatar.maxSide ||
            descriptor.width * descriptor.height >
                RegistrationAvatar.maxPixels) {
          throw const FormatException(
            'Выберите фото до 4096 пикселей на сторону и до 4 мегапикселей.',
          );
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
    return RegistrationAvatar(
      bytes: bytes,
      filename: file.name,
      subtype: subtype,
    );
  }

  Future<void> _submit() async {
    if (_submitting || _picking || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.session.registerAndSignIn(
        name: _name.text,
        email: _email.text,
        password: _password.text,
        avatar: _avatar,
      );
    } on RegistrationLoginFailure catch (error) {
      if (mounted) widget.onLoginFailure(error);
    } on AuthFailure catch (error) {
      if (mounted) setState(() => _error = authErrorMessage(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_submitting) widget.onBack();
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      spacing: 10,
                      children: [
                        Tooltip(
                          message: 'Назад',
                          child: TextButton(
                            onPressed: _submitting ? null : widget.onBack,
                            style: TextButton.styleFrom(
                              foregroundColor: theme.colorScheme.onSurface,
                              padding: const EdgeInsets.all(8),
                              minimumSize: const Size(36, 41),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              '←',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontSize: 20,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            'Создание аккаунта',
                            style: theme.textTheme.headlineSmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Form(
                      key: _form,
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          AuthField(
                            label: 'Имя',
                            controller: _name,
                            validator: validateName,
                            keyboardType: TextInputType.name,
                            enabled: !_submitting,
                          ),
                          const SizedBox(height: 10),
                          AuthField(
                            label: 'Логин',
                            controller: _email,
                            validator: validateEmail,
                            keyboardType: TextInputType.emailAddress,
                            enabled: !_submitting,
                          ),
                          const SizedBox(height: 10),
                          AuthField(
                            label: 'Пароль',
                            controller: _password,
                            validator: validatePassword,
                            keyboardType: TextInputType.visiblePassword,
                            textInputAction: TextInputAction.done,
                            enabled: !_submitting,
                            obscureText: true,
                            onSubmitted: _submit,
                          ),
                          const SizedBox(height: 10),
                          AuthFieldSurface(
                            child: Row(
                              children: [
                                Expanded(
                                  child: Semantics(
                                    button: true,
                                    hint: 'Необязательное поле',
                                    child: InkWell(
                                      borderRadius: fieldRadius,
                                      onTap: _picking || _submitting
                                          ? null
                                          : _pickAvatar,
                                      child: InputDecorator(
                                        decoration: const InputDecoration(
                                          labelText: 'Аватар',
                                        ),
                                        child: Text(
                                          _avatar?.filename ?? 'Выбрать фото',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodyMedium,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (_avatar != null)
                                  IconButton(
                                    tooltip: 'Убрать фото',
                                    onPressed: _submitting || _picking
                                        ? null
                                        : () => setState(() {
                                            _avatar = null;
                                            _avatarError = null;
                                          }),
                                    icon: const Icon(Icons.close),
                                  ),
                              ],
                            ),
                          ),
                          if (_avatarError case final String message) ...[
                            const SizedBox(height: 10),
                            AuthErrorText(message),
                          ],
                          if (_error case final String message) ...[
                            const SizedBox(height: 10),
                            AuthErrorText(message),
                          ],
                          const SizedBox(height: 10),
                          AuthButton(
                            label: _submitting
                                ? 'Создаём аккаунт…'
                                : 'Зарегистрироваться',
                            onPressed: _submitting || _picking ? null : _submit,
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
      ),
    );
  }
}
