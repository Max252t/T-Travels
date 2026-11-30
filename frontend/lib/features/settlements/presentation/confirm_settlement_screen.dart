import 'package:flutter/material.dart';

import '../../../core/ruble_amount.dart';
import '../../trips/presentation/trip_widgets.dart';
import '../domain/settlement_draft.dart';
import '../domain/settlements_repository.dart';

enum SettlementConfirmation { recorded, recommendationChanged }

class ConfirmSettlementScreen extends StatefulWidget {
  const ConfirmSettlementScreen({
    super.key,
    required this.repository,
    required this.draft,
  });

  final SettlementsRepository repository;
  final SettlementDraft draft;

  @override
  State<ConfirmSettlementScreen> createState() =>
      _ConfirmSettlementScreenState();
}

class _ConfirmSettlementScreenState extends State<ConfirmSettlementScreen> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: formatRubleAmount(
      widget.draft.lastPayment?.amountKopecks ??
          widget.draft.transfer.amountKopecks,
    ),
  );
  late bool _acknowledged =
      widget.draft.lastPayment?.acknowledgeDisputes ?? false;
  late bool _sendFailed = widget.draft.lastPayment != null;
  bool _sending = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  int? _parseAmount(String text) =>
      parseRubleAmount(text, maxKopecks: widget.draft.transfer.amountKopecks);

  Future<void> _confirm() async {
    if (_sending ||
        (widget.draft.hasOpenDisputes && !_acknowledged) ||
        !_form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    final payment = (
      toUserId: widget.draft.transfer.toUserId,
      amountKopecks: _parseAmount(_amount.text)!,
      financialRevision: widget.draft.financialRevision,
      acknowledgeDisputes: _acknowledged,
    );
    final key = widget.draft.recordAttempt(payment);
    setState(() {
      _sending = true;
      _sendFailed = false;
    });
    try {
      await widget.repository.createPayment(payment, idempotencyKey: key);
      if (mounted) Navigator.of(context).pop(SettlementConfirmation.recorded);
    } on SettlementRecommendationChanged {
      if (mounted) {
        Navigator.of(context).pop(SettlementConfirmation.recommendationChanged);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _sendFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    final text = Theme.of(context).textTheme;
    final suggested = formatRubleAmount(draft.transfer.amountKopecks);
    return PopScope(
      canPop: !_sending,
      child: Scaffold(
        appBar: const TripAppBar('Отметить погашение'),
        body: SafeArea(
          top: false,
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TripSurface(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      Text(
                        'Получатель · ${draft.transfer.toName}',
                        style: text.titleMedium,
                      ),
                      Text(
                        'Рекомендовано $suggested ₽',
                        style: text.bodyMedium,
                      ),
                      const Text(
                        'Приложение запишет погашение долга внутри поездки.',
                      ),
                      TextFormField(
                        controller: _amount,
                        enabled: !_sending,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Сумма погашения',
                          suffixText: '₽',
                          filled: true,
                          fillColor: Color(0xFFF5F7F6),
                        ),
                        validator: (value) =>
                            (_parseAmount(value ?? '') ?? 0) < 1
                            ? 'Введите сумму от 0,01 до $suggested ₽'
                            : null,
                      ),
                      if (draft.hasOpenDisputes) ...[
                        Text(
                          'В поездке есть спорные расходы',
                          style: text.labelLarge,
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _acknowledged,
                          onChanged: _sending
                              ? null
                              : (value) =>
                                    setState(() => _acknowledged = value!),
                          title: const Text(
                            'Подтверждаю погашение при открытых спорах',
                          ),
                          controlAffinity: ListTileControlAffinity.leading,
                        ),
                      ],
                      if (_sendFailed)
                        const Text(
                          'Не удалось подтвердить запись погашения. Повторите отправку.',
                        ),
                      FilledButton(
                        onPressed:
                            _sending ||
                                (draft.hasOpenDisputes && !_acknowledged)
                            ? null
                            : _confirm,
                        child: Text(
                          _sending
                              ? 'Записываем погашение…'
                              : 'Подтвердить погашение',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
