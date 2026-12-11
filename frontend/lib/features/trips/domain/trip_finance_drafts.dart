import '../../expenses/application/expense_draft_store.dart';
import '../../settlements/domain/settlement_draft.dart';

class TripFinanceDrafts {
  final expenses = ExpenseDraftStore();
  final settlements = <String, SettlementDraft>{};
}
