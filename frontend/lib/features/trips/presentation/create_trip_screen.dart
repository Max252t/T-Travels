import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';
import 'package:uuid/uuid.dart';

import '../../../app/app_theme.dart';
import '../domain/trip.dart';
import '../domain/trip_creation_draft.dart';
import '../domain/trips_repository.dart';
import 'trip_widgets.dart';

class CreateTripScreen extends StatefulWidget {
  const CreateTripScreen({
    super.key,
    required this.repository,
    required this.draft,
    required this.onCreated,
    this.imagePicker,
  });

  final TripsRepository repository;
  final TripCreationDraft draft;
  final ValueChanged<Trip> onCreated;
  final ImagePicker? imagePicker;

  @override
  State<CreateTripScreen> createState() => _CreateTripScreenState();
}

class _CreateTripScreenState extends State<CreateTripScreen> {
  static const _createError =
      'Не удалось подтвердить создание поездки. Попробуйте ещё раз.';

  final _formKey = GlobalKey<FormState>();
  late final _initialDetails = widget.draft.details;
  late final _name = TextEditingController(text: _initialDetails?.name);
  late final _destination = TextEditingController(
    text: _initialDetails?.destination,
  );
  late final _budget = TextEditingController(
    text: switch (_initialDetails) {
      final details? => formatTripAmount(details.budgetKopecks),
      null => null,
    },
  );
  final _uuid = const Uuid();
  late final _imagePicker = widget.imagePicker ?? ImagePicker();

  late DateTime? _startDate = _initialDetails?.startDate;
  late DateTime? _endDate = _initialDetails?.endDate;
  late SelectedTripCover? _cover = widget.draft.cover;
  Trip? _createdTrip;
  bool _busy = false;
  bool _pickingCover = false;
  late String? _error = _initialDetails == null ? null : _createError;
  String? _coverError;

  @override
  void dispose() {
    _name.dispose();
    _destination.dispose();
    _budget.dispose();
    super.dispose();
  }

  Future<void> _pickDate(
    FormFieldState<DateTime> field, {
    required bool start,
  }) async {
    final firstDate = start ? DateTime(1) : _startDate ?? DateTime(1);
    final current = field.value ?? DateUtils.dateOnly(DateTime.now());
    final choice = await showDatePicker(
      context: context,
      initialDate: current.isBefore(firstDate) ? firstDate : current,
      firstDate: firstDate,
      lastDate: DateTime(9999, 12, 31),
    );
    if (!mounted || choice == null) return;
    field.didChange(choice);
    if (start) {
      _startDate = choice;
    } else {
      _endDate = choice;
    }
  }

  Future<void> _pickCover() async {
    if (_busy || _pickingCover) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _pickingCover = true;
      _coverError = null;
    });
    try {
      final file = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 85,
      );
      if (!mounted || file == null) return;
      if (await file.length() > maxTripCoverBytes) {
        if (mounted) {
          setState(() => _coverError = 'Фото должно весить до 2 МБ.');
        }
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final contentType = lookupMimeType('', headerBytes: bytes);
      if (contentType != 'image/jpeg' && contentType != 'image/png') {
        setState(() => _coverError = 'Выберите фото в формате JPEG или PNG.');
        return;
      }
      final cover = TripCover(
        bytes: bytes,
        filename: file.name,
        contentType: contentType!,
      );
      final accepted = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) =>
              _CoverPreview(tripName: _name.text.trim(), cover: cover),
        ),
      );
      if (!mounted || accepted != true) return;
      setState(() => _cover = (cover: cover, key: _uuid.v4()));
    } on Exception {
      if (mounted) setState(() => _coverError = 'Не удалось открыть фото.');
    } finally {
      if (mounted) setState(() => _pickingCover = false);
    }
  }

  Future<void> _create() async {
    if (_busy || _pickingCover || !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final details = (
      name: _name.text.trim(),
      destination: _destination.text.trim(),
      startDate: _startDate!,
      endDate: _endDate!,
      budgetKopecks: parseTripBudget(_budget.text)!,
    );
    final key = widget.draft.recordAttempt(details, _cover);

    setState(() {
      _busy = true;
      _error = null;
    });
    final Trip trip;
    try {
      trip = await widget.repository.createTrip(details, idempotencyKey: key);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _createError;
        });
      }
      return;
    }
    if (!mounted) return;
    _createdTrip = trip;
    widget.onCreated(trip);
    if (_cover == null) {
      Navigator.of(context).pop();
    } else {
      await _uploadCover();
    }
  }

  Future<void> _uploadCover() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final selection = _cover!;
    try {
      await widget.repository.uploadCover(
        _createdTrip!.id,
        selection.cover,
        idempotencyKey: selection.key,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Не удалось загрузить обложку. Поездка уже в списке.';
        });
      }
    }
  }

  Widget _dateField({required bool start}) => FormField<DateTime>(
    initialValue: start ? _startDate : _endDate,
    validator: (value) {
      if (value == null) return 'Выберите дату';
      if (!start && _startDate != null && value.isBefore(_startDate!)) {
        return 'Дата окончания раньше даты начала';
      }
      return null;
    },
    builder: (field) => _ActionField(
      label: start ? 'Дата начала' : 'Дата окончания',
      value: field.value == null
          ? 'Выбрать дату'
          : MaterialLocalizations.of(context).formatCompactDate(field.value!),
      error: field.errorText,
      onTap: _busy ? null : () => _pickDate(field, start: start),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: const TripAppBar('Новая поездка'),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_createdTrip == null) _buildForm() else _buildCoverStatus(),
          ],
        ),
      ),
    ),
  );

  Widget _buildForm() => Form(
    key: _formKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        _textField('Название', _name, maxLength: 100),
        _textField('Куда', _destination, maxLength: 150),
        _dateField(start: true),
        _dateField(start: false),
        _textField('Общий бюджет', _budget, money: true),
        _ActionField(
          label: 'Обложка',
          value: _cover?.cover.filename ?? 'Добавить фото',
          onTap: _busy || _pickingCover ? null : _pickCover,
          error: _coverError,
          trailing: _cover == null
              ? null
              : IconButton(
                  tooltip: 'Удалить фото',
                  onPressed: _busy || _pickingCover
                      ? null
                      : () => setState(() {
                          _cover = null;
                          _coverError = null;
                        }),
                  icon: const Icon(Icons.close),
                ),
        ),
        if (_error case final error?) _formError(context, error),
        FilledButton(
          onPressed: _busy || _pickingCover ? null : _create,
          child: _busy
              ? const _ButtonProgress()
              : Text(_error == null ? 'Создать поездку' : 'Повторить создание'),
        ),
      ],
    ),
  );

  Widget _buildCoverStatus() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      Text('Поездка создана', style: Theme.of(context).textTheme.headlineSmall),
      if (_busy)
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircularProgressIndicator(),
          title: Text('Загружаем обложку'),
        ),
      if (_error case final error?) ...[
        _formError(context, error),
        FilledButton(
          onPressed: () {
            if (!_busy) _uploadCover();
          },
          child: const Text('Повторить загрузку фото'),
        ),
        FilledButton(
          style: secondaryButtonStyle,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('К списку поездок'),
        ),
      ],
    ],
  );

  Widget _textField(
    String label,
    TextEditingController controller, {
    int? maxLength,
    bool money = false,
  }) => TripSurface(
    radius: fieldRadius,
    child: TextFormField(
      enabled: !_busy,
      controller: controller,
      textCapitalization: money
          ? TextCapitalization.none
          : TextCapitalization.sentences,
      textInputAction: money ? TextInputAction.done : TextInputAction.next,
      keyboardType: money
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      style: Theme.of(context).textTheme.bodyMedium,
      decoration: InputDecoration(
        labelText: label,
        suffixText: money ? '₽' : null,
      ),
      validator: (value) {
        final text = value!.trim();
        if (text.isEmpty) return 'Заполните поле';
        if (money && parseTripBudget(text) == null) {
          return 'Введите сумму до 10 000 000 000 ₽ с точностью до копеек';
        }
        if (maxLength != null && text.runes.length > maxLength) {
          return 'Максимум $maxLength символов';
        }
        return null;
      },
    ),
  );
}

class _ActionField extends StatelessWidget {
  const _ActionField({
    required this.label,
    required this.value,
    required this.onTap,
    this.error,
    this.trailing,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;
  final String? error;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TripSurface(
      radius: fieldRadius,
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                  ),
                  Text(
                    value,
                    style: theme.textTheme.bodyMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (error case final message?) _formError(context, message),
                ],
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _CoverPreview extends StatelessWidget {
  const _CoverPreview({required this.tripName, required this.cover});

  final String tripName;
  final TripCover cover;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF6F7F8),
    appBar: TripAppBar(
      'Обложка поездки',
      subtitle: tripName.isEmpty ? null : tripName,
    ),
    body: SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ClipRRect(
            borderRadius: buttonRadius,
            child: Image.memory(
              cover.bytes,
              height: 136,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox(height: 136),
            ),
          ),
          const SizedBox(height: 10),
          _ActionField(
            label: 'Фото из галереи',
            value: cover.filename,
            onTap: null,
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Использовать фото'),
          ),
        ],
      ),
    ),
  );
}

class _ButtonProgress extends StatelessWidget {
  const _ButtonProgress();

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 18,
    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black87),
  );
}

Widget _formError(BuildContext context, String error) => Semantics(
  liveRegion: true,
  child: Text(
    error,
    style: TextStyle(color: Theme.of(context).colorScheme.error),
  ),
);
