import 'package:uuid/uuid.dart';

import 'expense.dart';

class ExpenseDraft {
  final _keys = <(ExpenseDetails, String), String>{};
  ExpenseInput? _lastInput;

  ExpenseInput? get lastInput => _lastInput;

  String recordAttempt(ExpenseInput input) {
    _lastInput = input;
    return _keys.putIfAbsent((
      input.details,
      input.participantIds.join(','),
    ), const Uuid().v4);
  }
}
