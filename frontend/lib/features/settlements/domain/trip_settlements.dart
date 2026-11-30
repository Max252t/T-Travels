typedef ParticipantBalance = ({String userId, String name, int amountKopecks});

typedef SuggestedTransfer = ({
  String fromName,
  String toName,
  int amountKopecks,
});

class TripSettlements {
  const TripSettlements({
    required this.balances,
    required this.transfers,
    required this.hasOpenDisputes,
    required this.optimal,
  });

  final List<ParticipantBalance> balances;
  final List<SuggestedTransfer> transfers;
  final bool hasOpenDisputes;
  final bool optimal;

  bool get allSettled =>
      transfers.isEmpty &&
      balances.every((balance) => balance.amountKopecks == 0);
}
