final _invitationCodePattern = RegExp(r'^[A-Z2-7]{26}$');

bool isInvitationCode(String code) => _invitationCodePattern.hasMatch(code);

class TripInvitation {
  const TripInvitation({required this.code, required this.expiresAt});

  factory TripInvitation.fromJson(Object? json) => switch (json) {
    {
      'id': final String id,
      'code': final String code,
      'expires_at': final String expiresAt,
    }
        when id.isNotEmpty && isInvitationCode(code) =>
      TripInvitation(code: code, expiresAt: DateTime.parse(expiresAt)),
    _ => throw const FormatException('Invalid invitation response'),
  };

  final String code;
  final DateTime expiresAt;
}

class InvitationFailure implements Exception {
  const InvitationFailure(this.code);

  final String code;
}
