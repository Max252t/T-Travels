import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/app_theme.dart';
import '../../trips/presentation/trip_widgets.dart';
import '../domain/trip_invitation.dart';
import 'invitation_error_message.dart';
import 'invitation_qr_scan_screen.dart';

class JoinByCodeScreen extends StatefulWidget {
  const JoinByCodeScreen({super.key, required this.onJoin});

  final Future<void> Function(String code) onJoin;

  @override
  State<JoinByCodeScreen> createState() => _JoinByCodeScreenState();
}

class _JoinByCodeScreenState extends State<JoinByCodeScreen> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  ({String? title, String message})? _error;
  bool _busy = false;

  Future<void> _scan() async {
    _focus.unfocus();
    final result = await Navigator.of(context).push<InvitationQrScanResult>(
      MaterialPageRoute(builder: (_) => const InvitationQrScanScreen()),
    );
    if (!mounted || result == null) return;
    final code = result.code;
    if (code == null) {
      _editCode();
      return;
    }
    setState(() {
      _code.value = TextEditingValue(
        text: code,
        selection: TextSelection.collapsed(offset: code.length),
      );
      _error = null;
    });
  }

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    } on PlatformException {
      if (mounted && !_busy) {
        setState(() {
          _error = (title: null, message: 'Не удалось прочитать буфер обмена.');
        });
      }
      return;
    }
    if (!mounted || _busy) return;
    setState(() {
      if (text == null || text.isEmpty) {
        _error = (title: null, message: 'В буфере обмена нет кода.');
      } else {
        _code.text = text;
        _code.selection = TextSelection.collapsed(offset: text.length);
        _error = null;
      }
    });
  }

  void _editCode() {
    setState(() => _error = null);
    _focus.requestFocus();
  }

  Future<void> _join() async {
    if (_busy) return;
    _focus.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onJoin(_code.text);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    } on InvitationFailure catch (error) {
      if (mounted) {
        setState(() {
          _error = (
            title: error.code == 'INVITATION_NOT_FOUND'
                ? 'Приглашение не найдено'
                : null,
            message: invitationErrorMessage(error),
          );
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final error = _error;
    final rejected = error?.title != null;
    return Scaffold(
      backgroundColor: rejected ? const Color(0xFFF6F7F8) : null,
      appBar: const TripAppBar('Вход по приглашению'),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TripSurface(
              radius: fieldRadius,
              child: TextField(
                controller: _code,
                focusNode: _focus,
                enabled: !_busy,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => rejected ? _editCode() : _join(),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                decoration: InputDecoration(
                  labelText: 'Код приглашения',
                  hintText: '26 символов',
                  suffixIcon: TextButton(
                    onPressed: _busy ? null : _paste,
                    child: const Text('Вставить'),
                  ),
                ),
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Semantics(
                  liveRegion: true,
                  child: Container(
                    decoration: const BoxDecoration(
                      color: Color(0xFFFFF1CC),
                      borderRadius: buttonRadius,
                    ),
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        if (error.title case final title?)
                          Text(title, style: text.labelLarge),
                        Text(error.message, style: text.bodyMedium),
                      ],
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _busy ? null : (rejected ? _editCode : _join),
              child: Text(
                _busy ? 'Вступаем…' : (rejected ? 'Изменить код' : 'Вступить'),
              ),
            ),
            if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                style: secondaryButtonStyle,
                onPressed: _busy ? null : _scan,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Сканировать QR-код'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
