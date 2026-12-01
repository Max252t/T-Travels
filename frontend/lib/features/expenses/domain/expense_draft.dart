import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'expense.dart';

class ExpenseDraftStore {
  ExpenseDraft? pending;
}

class ExpenseDraft {
  final _keys = <(ExpenseDetails, ExpenseSplitType, String, String?), String>{};
  ExpenseInput? _lastInput;

  ExpenseInput? get lastInput => _lastInput;

  String recordAttempt(ExpenseInput input) {
    _lastInput = input;
    return _keys.putIfAbsent((
      input.details,
      input.splitType,
      jsonEncode(input.shares),
      input.description,
    ), const Uuid().v4);
  }
}
