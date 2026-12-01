import 'package:flutter/material.dart';

import '../../../app/app_theme.dart';
import '../../../core/ruble_amount.dart';
import '../../trips/presentation/trip_widgets.dart';
import '../domain/expense.dart';
import '../domain/expense_draft.dart';
import '../domain/expenses_repository.dart';
import 'expense_categories.dart';

class CreateExpenseScreen extends StatefulWidget {
  const CreateExpenseScreen({
    super.key,
    required this.repository,
    required this.draft,
  });

  final ExpensesRepository repository;
  final ExpenseDraft draft;

  @override
  State<CreateExpenseScreen> createState() => _CreateExpenseScreenState();
}

class _CreateExpenseScreenState extends State<CreateExpenseScreen> {
  static const _saveFailure = 'Не удалось подтвердить сохранение расхода.';

  final _form = GlobalKey<FormState>();
  late final _initial = widget.draft.lastInput;
  late final _submittedIds = _initial?.shares.keys.toSet() ?? <String>{};
  late Set<String> _selectedIds = _submittedIds;
  late ExpenseSplitType _splitType =
      _initial?.splitType ?? ExpenseSplitType.equal;
  late final _shareTexts = <ExpenseSplitType, Map<String, String>>{
    ExpenseSplitType.exact: {},
    ExpenseSplitType.percentage: {},
    if (_initial case final input?)
      if (input.splitType != ExpenseSplitType.equal)
        input.splitType: {
          for (final share in input.shares.entries)
            share.key: formatRubleAmount(share.value!),
        },
  };
  late final _title = TextEditingController(text: _initial?.details.title);
  late final _amount = TextEditingController(
    text: switch (_initial) {
      final input? => formatRubleAmount(input.details.amountKopecks),
      null => null,
    },
  );
  late DateTime _date =
      _initial?.details.date ?? DateUtils.dateOnly(DateTime.now());
  late String? _payerId = _initial?.details.payerId;
  late String? _category = _initial?.details.category;
  late String? _saveError = _initial == null ? null : _saveFailure;
  late Future<List<ExpenseMember>> _members = widget.repository.listMembers();
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
    );
    if (mounted && date != null) setState(() => _date = date);
  }

  int? _parseShare(String text) => switch (_splitType) {
    ExpenseSplitType.equal => null,
    ExpenseSplitType.exact => parseRubleAmount(text),
    ExpenseSplitType.percentage =>
      RegExp(r'^\d+(?:[,.]\d{1,2})?$').hasMatch(text.trim())
          ? parseRubleAmount(text)
          : null,
  };

  int? get _splitDifference {
    final target = switch (_splitType) {
      ExpenseSplitType.equal => null,
      ExpenseSplitType.exact => parseRubleAmount(_amount.text),
      ExpenseSplitType.percentage => 10000,
    };
    if (target == null || target <= 0) return null;

    var difference = target;
    final texts = _shareTexts[_splitType]!;
    for (final id in _selectedIds) {
      final text = texts[id]?.trim() ?? '';
      if (text.isEmpty) continue;
      final share = _parseShare(text);
      if (share == null) return null;
      difference -= share;
    }
    return difference;
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    if (_splitType != ExpenseSplitType.equal && _splitDifference != 0) return;
    FocusScope.of(context).unfocus();
    final input = ExpenseInput(
      (
        title: _title.text.trim(),
        amountKopecks: parseRubleAmount(_amount.text)!,
        date: _date,
        category: _category!,
        payerId: _payerId!,
      ),
      _splitType,
      {
        for (final id in _selectedIds)
          id: _splitType == ExpenseSplitType.equal
              ? null
              : _parseShare(_shareTexts[_splitType]![id]!)!,
      },
    );
    final key = widget.draft.recordAttempt(input);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final expense = await widget.repository.createExpense(
        input,
        idempotencyKey: key,
      );
      if (mounted) Navigator.of(context).pop(expense);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = _saveFailure;
        });
      }
    }
  }

  void _retryMembers() =>
      setState(() => _members = widget.repository.listMembers());

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: const TripAppBar('Новый расход'),
      body: SafeArea(
        top: false,
        child: FutureBuilder<List<ExpenseMember>>(
          future: _members,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final members = snapshot.data;
            if (members == null || (members.isEmpty && _initial == null)) {
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TripLoadError(
                    message: members == null
                        ? 'Не удалось загрузить участников'
                        : 'В поездке нет доступных участников',
                    onRetry: _retryMembers,
                  ),
                ],
              );
            }
            return _buildForm(members);
          },
        ),
      ),
    ),
  );

  Widget _buildForm(List<ExpenseMember> members) {
    final memberIds = members.map((member) => member.id).toSet();
    final submittedPayer = _initial?.details.payerId;
    final splitMembers = [
      ...members,
      for (final id in _submittedIds.difference(memberIds))
        (id: id, name: 'Бывший участник'),
    ];
    final textTheme = Theme.of(context).textTheme;
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              _field(
                TextFormField(
                  enabled: !_saving,
                  controller: _title,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Название'),
                  validator: (value) {
                    final title = value!.trim();
                    if (title.isEmpty) return 'Введите название';
                    if (title.runes.length > 120) {
                      return 'Максимум 120 символов';
                    }
                    return null;
                  },
                ),
              ),
              _field(
                TextFormField(
                  enabled: !_saving,
                  controller: _amount,
                  onChanged: (_) {
                    if (_splitType == ExpenseSplitType.exact) setState(() {});
                  },
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Сумма',
                    suffixText: '₽',
                  ),
                  validator: (value) {
                    final amount = parseRubleAmount(value ?? '');
                    return amount == null || amount <= 0
                        ? 'Введите сумму от 0,01 до 10 000 000 000 ₽'
                        : null;
                  },
                ),
              ),
              TripSurface(
                radius: fieldRadius,
                onTap: _saving ? null : _pickDate,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Дата',
                    suffixIcon: Icon(Icons.calendar_today_outlined),
                  ),
                  child: Text(
                    MaterialLocalizations.of(context).formatCompactDate(_date),
                  ),
                ),
              ),
              _field(
                DropdownButtonFormField<String>(
                  initialValue: _category,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Категория'),
                  items: [
                    for (final entry in expenseCategories.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: _saving ? null : (value) => _category = value,
                  validator: (value) =>
                      value == null ? 'Выберите категорию' : null,
                ),
              ),
              _field(
                DropdownButtonFormField<String>(
                  initialValue: _payerId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Плательщик'),
                  items: [
                    for (final member in members)
                      DropdownMenuItem(
                        value: member.id,
                        child: Text(
                          member.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    if (submittedPayer != null &&
                        !memberIds.contains(submittedPayer))
                      DropdownMenuItem(
                        value: submittedPayer,
                        enabled: false,
                        child: const Text('Бывший участник'),
                      ),
                  ],
                  onChanged: _saving ? null : (value) => _payerId = value,
                  validator: (value) =>
                      value == null ? 'Выберите плательщика' : null,
                ),
              ),
              Text('Участники расхода', style: textTheme.titleMedium),
              FormField<Set<String>>(
                initialValue: _submittedIds,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Выберите хотя бы одного участника';
                  }
                  if (value.length > 100) {
                    return 'Можно выбрать до 100 участников';
                  }
                  return null;
                },
                builder: (field) => TripSurface(
                  radius: fieldRadius,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final member in splitMembers)
                        CheckboxListTile(
                          title: Text(member.name),
                          controlAffinity: ListTileControlAffinity.leading,
                          value: field.value!.contains(member.id),
                          onChanged: _saving
                              ? null
                              : (selected) {
                                  final ids = {...field.value!};
                                  if (selected == true) {
                                    ids.add(member.id);
                                  } else {
                                    ids.remove(member.id);
                                  }
                                  field.didChange(ids);
                                  setState(() => _selectedIds = ids);
                                },
                        ),
                      if (field.errorText case final error?)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          child: _errorText(error),
                        ),
                    ],
                  ),
                ),
              ),
              if (_selectedIds.isNotEmpty) ..._buildSplitFields(splitMembers),
              if (_saveError case final error?) _errorText(error),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(
                  _saving
                      ? 'Сохраняем…'
                      : _saveError == null
                      ? 'Сохранить расход'
                      : 'Повторить сохранение',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _buildSplitFields(List<ExpenseMember> members) {
    final difference = _splitDifference;
    final unit = _splitType == ExpenseSplitType.exact ? '₽' : '%';
    final remaining = difference == null
        ? null
        : '${formatRubleAmount(difference.abs())}\u00a0$unit';
    return [
      _field(
        DropdownButtonFormField<ExpenseSplitType>(
          initialValue: _splitType,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Способ деления'),
          items: const [
            DropdownMenuItem(
              value: ExpenseSplitType.equal,
              child: Text('Поровну'),
            ),
            DropdownMenuItem(
              value: ExpenseSplitType.exact,
              child: Text('По суммам'),
            ),
            DropdownMenuItem(
              value: ExpenseSplitType.percentage,
              child: Text('По процентам'),
            ),
          ],
          onChanged: _saving
              ? null
              : (value) => setState(() => _splitType = value!),
        ),
      ),
      if (_splitType != ExpenseSplitType.equal)
        for (final member in members)
          if (_selectedIds.contains(member.id))
            _field(
              TextFormField(
                key: ValueKey((_splitType, member.id)),
                enabled: !_saving,
                initialValue: _shareTexts[_splitType]![member.id],
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Доля · ${member.name}',
                  suffixText: unit,
                ),
                onChanged: (text) =>
                    setState(() => _shareTexts[_splitType]![member.id] = text),
                validator: (text) => _parseShare(text ?? '') == null
                    ? 'Введите долю с точностью до двух знаков'
                    : null,
              ),
            ),
      if (remaining != null)
        Semantics(
          liveRegion: true,
          child: Text(
            switch (difference!) {
              > 0 => 'Осталось распределить $remaining',
              < 0 => 'Превышение на $remaining',
              _ => 'Распределено полностью',
            },
            style: difference < 0
                ? TextStyle(color: Theme.of(context).colorScheme.error)
                : null,
          ),
        ),
    ];
  }

  Widget _field(Widget child) => TripSurface(radius: fieldRadius, child: child);

  Widget _errorText(String error) => Semantics(
    liveRegion: true,
    child: Text(
      error,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}
