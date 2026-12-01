import 'package:uuid/uuid.dart';

class OpenDisputeAttempt {
  OpenDisputeAttempt(String reason) : reason = reason.trim() {
    if (!isValidReason(this.reason)) {
      throw ArgumentError('Dispute reason must contain 1–1000 characters');
    }
  }

  static bool isValidReason(String reason) {
    final trimmed = reason.trim();
    return trimmed.isNotEmpty &&
        trimmed.runes.length <= 1000 &&
        !trimmed.contains('\u0000');
  }

  final String reason;
  final String idempotencyKey = const Uuid().v4();
}

class ResolveDisputeAttempt {
  ResolveDisputeAttempt({required this.disputeId});

  final String disputeId;
  final String idempotencyKey = const Uuid().v4();
}
