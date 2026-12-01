import 'package:flutter/material.dart';

import '../../../app/app_theme.dart';
import '../../../core/ruble_amount.dart';
import '../../trips/presentation/trip_widgets.dart';
import '../application/expense_edit_session.dart';
import '../domain/expense.dart';
import '../domain/expense_draft.dart';
import '../domain/expenses_repository.dart';
import 'expense_categories.dart';

class ExpenseFormScreen extends StatefulWidget {
  const ExpenseFormScreen.create({
    super.key,
    required this.repository,
    required ExpenseDraft this.draft,
  }) : edit = null;

  const ExpenseFormScreen.edit({
    super.key,
    required this.repository,
    required ExpenseEditSession this.edit,
  }) : draft = null;

  final ExpensesRepository repository;
  final ExpenseDraft? draft;
  final ExpenseEditSession? edit;

  @override
  State<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

class _ExpenseFormScreenState extends State<ExpenseFormScreen> {
  static const _saveFailure = 'Не удалось подтвердить сохранение расхода.';
  static const _reloadFailure =
      'Правка сохранена. Не удалось загрузить актуальный расход.';

  final _form = GlobalKey<FormState>();
  late final _initial =
      widget.edit?.pendingEdit ??
      widget.edit?.conflict?.attemptedEdit ??
      widget.edit?.expense?.toInput() ??
      widget.draft?.lastInput;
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
            if (share.value case final value?)
              share.key: formatRubleAmount(value),
        },
  };
  late final _title = TextEditingController(text: _initial?.details.title);
  late final _description = TextEditingController(text: _initial?.description);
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
  late String? _saveError = _retryRead
      ? _reloadFailure
      : widget.draft?.lastInput != null || _retryEdit
      ? _saveFailure
      : null;
  late Future<List<ExpenseMember>> _members = widget.repository.listMembers();
  bool _saving = false;
  bool get _editing => widget.edit != null;
  bool get _retryEdit => widget.edit?.canRetry ?? false;
  bool get _retryRead => widget.edit?.awaitingRefresh ?? false;
  bool get _readOnly => _saving || _retryEdit;

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _description.dispose();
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
    if (_saving) return;
    if (_retryEdit) {
      await _submitEdit(widget.edit!.retry);
      return;
    }
    if (!_form.currentState!.validate()) return;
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
      description: _description.text.isEmpty ? null : _description.text,
    );
    if (widget.edit case final edit?) {
      await _submitEdit(() => edit.save(input));
      return;
    }
    final key = widget.draft!.recordAttempt(input);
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

  Future<void> _submitEdit(Future<void> Function() submit) async {
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await submit();
      if (!mounted) return;
      if (widget.edit!.conflict == null) {
        Navigator.of(context).pop(widget.edit!.expense);
      }
    } on ExpenseRequestFailure catch (failure) {
      if (mounted) {
        setState(() {
          _saveError = _retryRead
              ? _reloadFailure
              : failure.message ?? _saveFailure;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _saveError = _retryRead ? _reloadFailure : _saveFailure);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _retryMembers() => setState(() {
    _members = widget.repository.listMembers();
  });

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: _editing
          ? TripAppBar(
              'Редактировать расход',
              subtitle: _initial!.details.title,
            )
          : const TripAppBar('Новый расход'),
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
            final conflict = widget.edit?.conflict;
            return conflict == null
                ? _buildForm(members)
                : _buildConflict(conflict, members);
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
    final titleField = _field(
      TextFormField(
        enabled: !_readOnly,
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
    );
    final amountField = _field(
      TextFormField(
        enabled: !_readOnly,
        controller: _amount,
        onChanged: (_) {
          if (_splitType == ExpenseSplitType.exact) setState(() {});
        },
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Сумма', suffixText: '₽'),
        validator: (value) {
          final amount = parseRubleAmount(value ?? '');
          return amount == null || amount <= 0
              ? 'Введите сумму от 0,01 до 10 000 000 000 ₽'
              : null;
        },
      ),
    );
    final dateField = TripSurface(
      radius: fieldRadius,
      onTap: _readOnly ? null : _pickDate,
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Дата',
          suffixIcon: Icon(Icons.calendar_today_outlined),
        ),
        child: Text(MaterialLocalizations.of(context).formatCompactDate(_date)),
      ),
    );
    final categoryField = _field(
      DropdownButtonFormField<String>(
        initialValue: _category,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Категория'),
        items: [
          if (_category case final stored?
              when !expenseCategories.containsKey(stored))
            DropdownMenuItem(value: stored, child: Text(stored)),
          for (final entry in expenseCategories.entries)
            DropdownMenuItem(value: entry.key, child: Text(entry.value)),
        ],
        onChanged: _readOnly ? null : (value) => _category = value,
        validator: (value) => value == null ? 'Выберите категорию' : null,
      ),
    );
    final payerField = _field(
      DropdownButtonFormField<String>(
        initialValue: _payerId,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Плательщик'),
        items: [
          for (final member in members)
            DropdownMenuItem(
              value: member.id,
              child: Text(member.name, overflow: TextOverflow.ellipsis),
            ),
          if (submittedPayer != null && !memberIds.contains(submittedPayer))
            DropdownMenuItem(
              value: submittedPayer,
              enabled: false,
              child: const Text('Бывший участник'),
            ),
        ],
        onChanged: _readOnly ? null : (value) => _payerId = value,
        validator: (value) => value == null ? 'Выберите плательщика' : null,
      ),
    );
    final splitFields = <Widget>[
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
                  onChanged: _readOnly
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
    ];
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (_editing) ...[
                amountField,
                payerField,
                _editFields(
                  'Доли',
                  splitFields,
                  icon: Icons.add,
                  subtitle: _splitLabel(_splitType),
                ),
                _editFields('Сведения о расходе', [
                  titleField,
                  dateField,
                  categoryField,
                  _field(
                    TextFormField(
                      enabled: !_readOnly,
                      controller: _description,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: 'Описание'),
                      validator: (value) => (value?.runes.length ?? 0) > 1000
                          ? 'Максимум 1000 символов'
                          : null,
                    ),
                  ),
                ]),
              ] else ...[
                titleField,
                amountField,
                dateField,
                categoryField,
                payerField,
                ...splitFields,
              ],
              if (_saveError case final error?) _errorText(error),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(
                  _saving
                      ? 'Сохраняем…'
                      : _retryRead
                      ? 'Повторить загрузку'
                      : _retryEdit || (!_editing && _saveError != null)
                      ? 'Повторить сохранение'
                      : _editing
                      ? 'Сохранить правку'
                      : 'Сохранить расход',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _editFields(
    String title,
    List<Widget> fields, {
    IconData? icon,
    String? subtitle,
  }) => TripSurface(
    radius: fieldRadius,
    child: ExpansionTile(
      maintainState: true,
      title: Text(title),
      leading: icon == null ? null : Icon(icon),
      subtitle: subtitle == null ? null : Text(subtitle),
      shape: const Border(),
      collapsedShape: const Border(),
      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      children: [
        Column(
          spacing: 12,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: fields,
        ),
      ],
    ),
  );

  Widget _buildConflict(
    ExpenseEditConflict conflict,
    List<ExpenseMember> members,
  ) {
    final latest = conflict.latest;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Расход уже был изменён',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        if (latest == null) ...[
          if (_saveError case final error?) _errorText(error),
          FilledButton(
            onPressed: _saving
                ? null
                : () => _submitEdit(widget.edit!.reloadConflict),
            child: const Text('Загрузить актуальный расход'),
          ),
        ] else ...[
          _conflictValues('Ваша правка', conflict.attemptedEdit!, members),
          const SizedBox(height: 12),
          _conflictValues('Актуальные данные', latest.toInput(), members),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _saving
                ? null
                : () {
                    widget.edit!.acknowledgeConflict();
                    Navigator.of(context).pop(latest);
                  },
            child: const Text('Вернуться к актуальному расходу'),
          ),
        ],
      ],
    );
  }

  Widget _conflictValues(
    String heading,
    ExpenseInput input,
    List<ExpenseMember> members,
  ) {
    final names = {for (final member in members) member.id: member.name};
    final details = input.details;
    final date = MaterialLocalizations.of(context)
        .formatCompactDate(details.date);
    final category = expenseCategories[details.category] ?? details.category;
    final payer = names[details.payerId] ?? 'Бывший участник';
    return TripSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        spacing: 6,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(heading, style: Theme.of(context).textTheme.titleMedium),
          Text('$date · $category · Оплатил $payer'),
          Text(
            '${details.title} · ${formatRubleAmount(details.amountKopecks)} ₽',
          ),
          if (input.description case final description?) Text(description),
          Text(_splitLabel(input.splitType)),
          for (final share in input.shares.entries)
            Text(switch (input.splitType) {
              ExpenseSplitType.equal => names[share.key] ?? 'Бывший участник',
              ExpenseSplitType.exact =>
                '${names[share.key] ?? 'Бывший участник'} · ${formatRubleAmount(share.value!)} ₽',
              ExpenseSplitType.percentage =>
                '${names[share.key] ?? 'Бывший участник'} · ${formatRubleAmount(share.value!)} %',
            }),
        ],
      ),
    );
  }

  static String _splitLabel(ExpenseSplitType type) => switch (type) {
    ExpenseSplitType.equal => 'Поровну',
    ExpenseSplitType.exact => 'По суммам',
    ExpenseSplitType.percentage => 'По процентам',
  };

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
          onChanged: _readOnly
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
                enabled: !_readOnly,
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
