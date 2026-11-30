typedef ParticipantBalance = ({String userId, String name, int amountKopecks});

typedef SuggestedTransfer = ({
  String fromUserId,
  String toUserId,
  String fromName,
  String toName,
  int amountKopecks,
});

class TripSettlements {
  const TripSettlements({
    required this.balances,
    required this.transfers,
    required this.financialRevision,
    required this.hasOpenDisputes,
    required this.optimal,
  });

  final List<ParticipantBalance> balances;
  final List<SuggestedTransfer> transfers;
  final int financialRevision;
  final bool hasOpenDisputes;
  final bool optimal;

  bool get allSettled =>
      transfers.isEmpty &&
      balances.every((balance) => balance.amountKopecks == 0);
}
