import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../trips/presentation/trip_widgets.dart';
import '../data/invitations_repository.dart';
import '../domain/trip_invitation.dart';
import 'invitation_error_message.dart';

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

  Future<void> _copy(String code) async {
    String message;
    try {
      await Clipboard.setData(ClipboardData(text: code));
      message = 'Код скопирован';
    } on PlatformException {
      message = 'Не удалось скопировать код.';
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const TripAppBar('Пригласить по коду'),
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
          final localizations = MaterialLocalizations.of(context);
          final expires = invitation.expiresAt.toLocal();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TripSurface(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    const Text('Код приглашения'),
                    SelectableText(
                      invitation.code,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      'Действует до ${localizations.formatCompactDate(expires)}'
                      ', ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(expires))}',
                    ),
                    FilledButton(
                      onPressed: () => _copy(invitation.code),
                      child: const Text('Скопировать код'),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
