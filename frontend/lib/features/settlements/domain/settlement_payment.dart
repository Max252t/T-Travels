typedef SettlementPayment = ({
  String toUserId,
  int amountKopecks,
  int financialRevision,
  bool acknowledgeDisputes,
});

typedef SettlementHistoryEntry = ({
  String id,
  String fromUserId,
  String toUserId,
  int amountKopecks,
  DateTime createdAt,
});

typedef SettlementHistoryPage = ({
  List<SettlementHistoryEntry> entries,
  String snapshotRevision,
});
