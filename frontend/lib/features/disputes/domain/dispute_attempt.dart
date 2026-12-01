import 'package:uuid/uuid.dart';

class OpenDisputeAttempt {
  OpenDisputeAttempt(String reason) : reason = reason.trim() {
    if (this.reason.isEmpty ||
        this.reason.runes.length > 1000 ||
        this.reason.contains('\u0000')) {
      throw ArgumentError('Dispute reason must contain 1–1000 characters');
    }
  }

  final String reason;
  final String idempotencyKey = const Uuid().v4();
}

class ResolveDisputeAttempt {
  ResolveDisputeAttempt({required this.disputeId});

  final String disputeId;
  final String idempotencyKey = const Uuid().v4();
}
