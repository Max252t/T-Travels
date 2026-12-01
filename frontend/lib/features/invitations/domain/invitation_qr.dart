import 'trip_invitation.dart';

String? parseInvitationQr(String? payload) {
  if (payload == null || payload.length != 26 || !isInvitationCode(payload)) {
    return null;
  }
  return payload;
}
