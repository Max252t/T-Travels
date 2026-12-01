import 'package:uuid/uuid.dart';

import 'settlement_payment.dart';
import 'trip_settlements.dart';

class SettlementDraft {
  SettlementDraft(this.transfer, TripSettlements settlements)
    : financialRevision = settlements.financialRevision,
      hasOpenDisputes = settlements.hasOpenDisputes;

  final SuggestedTransfer transfer;
  final int financialRevision;
  final bool hasOpenDisputes;
  final _keys = <SettlementPayment, String>{};
  SettlementPayment? _lastPayment;

  SettlementPayment? get lastPayment => _lastPayment;

  String recordAttempt(SettlementPayment payment) {
    _lastPayment = payment;
    return _keys.putIfAbsent(payment, const Uuid().v4);
  }
}
