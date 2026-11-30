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
  final _shares = GlobalKey<FormFieldState<Set<String>>>();
  late final _initial = widget.draft.lastInput;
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

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final input = ExpenseInput((
      title: _title.text.trim(),
      amountKopecks: parseRubleAmount(_amount.text)!,
      date: _date,
      category: _category!,
      payerId: _payerId!,
    ), _shares.currentState!.value!);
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
            if (members == null || members.isEmpty) {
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
    final submittedShares = _initial?.participantIds.toSet() ?? <String>{};
    final submittedPayer = _initial?.details.payerId;
    final splitMembers = [
      ...members,
      for (final id in submittedShares.difference(memberIds))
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
              Text('Разделить поровну', style: textTheme.titleMedium),
              FormField<Set<String>>(
                key: _shares,
                initialValue: submittedShares,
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

  Widget _field(Widget child) => TripSurface(radius: fieldRadius, child: child);

  Widget _errorText(String error) => Semantics(
    liveRegion: true,
    child: Text(
      error,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}
