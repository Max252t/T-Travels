import '../../expenses/domain/expense_draft.dart';
import '../../settlements/domain/settlement_draft.dart';

class TripFinanceDrafts {
  final expenses = ExpenseDraftStore();
  final settlements = <String, SettlementDraft>{};
}
