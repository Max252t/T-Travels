import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/app_theme.dart';
import '../../trips/presentation/trip_widgets.dart';
import '../data/invitations_repository.dart';
import '../domain/trip_invitation.dart';
import 'invitation_error_message.dart';
import 'invitation_qr_code.dart';

class InviteByCodeScreen extends StatefulWidget {
  const InviteByCodeScreen({
    super.key,
    required this.repository,
    required this.tripId,
  });

  final InvitationsRepository repository;
  final String tripId;

  @override
  State<InviteByCodeScreen> createState() => _InviteByCodeScreenState();
}

class _InviteByCodeScreenState extends State<InviteByCodeScreen> {
  late Future<TripInvitation> _invitation = widget.repository.create(
    widget.tripId,
  );
  String? _copyStatus;

  Future<void> _copy(String code) async {
    String message;
    try {
      await Clipboard.setData(ClipboardData(text: code));
      message = 'Код скопирован';
    } on PlatformException {
      message = 'Не удалось скопировать код.';
    }
    if (mounted) setState(() => _copyStatus = message);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF6F7F8),
    appBar: const TripAppBar('Пригласить'),
    body: SafeArea(
      top: false,
      child: FutureBuilder<TripInvitation>(
        future: _invitation,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final invitation = snapshot.data;
          if (invitation == null) {
            final error = snapshot.error;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TripLoadError(
                  message: error is InvitationFailure
                      ? invitationErrorMessage(error)
                      : 'Не удалось получить код приглашения.',
                  onRetry: () {
                    final retry = widget.repository.create(widget.tripId);
                    setState(() {
                      _invitation = retry;
                    });
                  },
                ),
              ],
            );
          }
          final theme = Theme.of(context);
          final localizations = MaterialLocalizations.of(context);
          final expires = invitation.expiresAt.toLocal();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                decoration: const BoxDecoration(
                  color: Color(0xFF242424),
                  borderRadius: fieldRadius,
                ),
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    Text(
                      'КОД ПРИГЛАШЕНИЯ',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    SelectableText(
                      invitation.code,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      'Действует до ${localizations.formatCompactDate(expires)}'
                      ', ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(expires))}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: const Color(0xFFD8D8D8),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: InvitationQrCode(code: invitation.code, size: 148),
              ),
              if (_copyStatus case final message?)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Semantics(
                    liveRegion: true,
                    child: Container(
                      decoration: const BoxDecoration(
                        color: Color(0xFFEBECEF),
                        borderRadius: buttonRadius,
                      ),
                      padding: const EdgeInsets.all(12),
                      child: Text(message, style: theme.textTheme.labelMedium),
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              FilledButton(
                style: secondaryButtonStyle,
                onPressed: () => _copy(invitation.code),
                child: const Text('Скопировать код'),
              ),
            ],
          );
        },
      ),
    ),
  );
}
