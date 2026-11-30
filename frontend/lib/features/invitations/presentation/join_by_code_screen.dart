import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../trips/presentation/trip_widgets.dart';
import '../data/invitations_repository.dart';
import '../domain/trip_invitation.dart';
import 'invitation_error_message.dart';

class JoinByCodeScreen extends StatefulWidget {
  const JoinByCodeScreen({super.key, required this.repository});

  final InvitationsRepository repository;

  @override
  State<JoinByCodeScreen> createState() => _JoinByCodeScreenState();
}

class _JoinByCodeScreenState extends State<JoinByCodeScreen> {
  final _code = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    } on PlatformException {
      if (mounted && !_busy) {
        setState(() => _error = 'Не удалось прочитать буфер обмена.');
      }
      return;
    }
    if (!mounted || _busy) return;
    setState(() {
      if (text == null || text.isEmpty) {
        _error = 'В буфере обмена нет кода.';
      } else {
        _code.text = text;
        _code.selection = TextSelection.collapsed(offset: text.length);
        _error = null;
      }
    });
  }

  Future<void> _join() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final trip = await widget.repository.join(_code.text);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(trip);
      }
    } on InvitationFailure catch (error) {
      if (mounted) setState(() => _error = invitationErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const TripAppBar('Вступить по коду'),
    body: SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TripSurface(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                TextField(
                  controller: _code,
                  enabled: !_busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _join(),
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
                if (_error case final String error)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                FilledButton(
                  onPressed: _busy ? null : _join,
                  child: Text(_busy ? 'Вступаем…' : 'Вступить'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
