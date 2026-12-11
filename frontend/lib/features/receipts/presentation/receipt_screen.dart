import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/api_scope.dart';
import '../../../app/app_theme.dart';
import '../application/receipt_controller.dart';
import '../data/http_receipts_repository.dart';
import '../data/receipt_photo_picker.dart';
import '../domain/expense_receipt.dart';
import '../domain/receipt_photo.dart';

enum _ReceiptPage { add, attached, view, replace }

enum _ReceiptMenuAction { replace, delete }

class ReceiptScreen extends StatefulWidget {
  const ReceiptScreen({
    super.key,
    required this.tripId,
    required this.expenseId,
    required this.initialReceipt,
    required this.canEdit,
    this.expenseTitle,
    this.expenseDate,
    this.onChanged,
    this.imagePicker,
  });

  final String tripId;
  final String expenseId;
  final ExpenseReceipt? initialReceipt;
  final bool canEdit;
  final String? expenseTitle;
  final DateTime? expenseDate;
  final ValueChanged<ExpenseReceipt?>? onChanged;
  final ImagePicker? imagePicker;

  @override
  State<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends State<ReceiptScreen> {
  static const _background = Color(0xFFF6F7F8);
  static const _cardColor = Color(0xFFECEEF0);

  late final _picker = ReceiptPhotoPicker(widget.imagePicker ?? ImagePicker());
  late final _controller = _makeController();
  late var _page = widget.initialReceipt == null
      ? _ReceiptPage.add
      : _ReceiptPage.view;

  Future<Uint8List>? _download;
  String? _pickError;
  ReceiptAction? _failedMutation;
  bool _picking = false;

  bool get _mutating =>
      _controller.action == ReceiptAction.upload ||
      _controller.action == ReceiptAction.delete;

  ReceiptController _makeController() {
    final api = ApiScope.of(context);
    return ReceiptController(
      HttpReceiptsRepository(
        api.client,
        api.baseUri,
        tripId: widget.tripId,
        expenseId: widget.expenseId,
      ),
      initialReceipt: widget.initialReceipt,
      canEdit: widget.canEdit,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_page == _ReceiptPage.view) _download ??= _controller.download();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _viewReceipt() {
    if (_controller.action != null) return;
    final download = _controller.download();
    setState(() {
      _page = _ReceiptPage.view;
      _download = download;
      _failedMutation = null;
    });
  }

  Future<void> _pickPhoto() async {
    if (_picking || _controller.action != null) return;
    setState(() {
      _picking = true;
      _pickError = null;
    });
    try {
      final photo = await _picker.pick(ImageSource.gallery);
      if (!mounted || photo == null) return;
      _controller.selectPhoto(photo);
      setState(() => _failedMutation = null);
    } on InvalidReceiptPhoto catch (error) {
      if (!mounted) return;
      setState(() {
        _pickError = switch (error.problem) {
          ReceiptPhotoProblem.tooLarge => 'Фото должно весить до 5 МиБ.',
          ReceiptPhotoProblem.unsupported =>
            'Выберите фото в формате JPEG или PNG.',
          ReceiptPhotoProblem.dimensions =>
            'Выберите фото до 4096 пикселей на сторону и до 12 мегапикселей.',
          ReceiptPhotoProblem.unreadable => 'Не удалось прочитать фото.',
        };
      });
    } on Exception {
      if (mounted) setState(() => _pickError = 'Не удалось открыть фото.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _upload() async {
    if (_picking || _controller.action != null) return;
    setState(() {
      _failedMutation = null;
      _pickError = null;
    });
    try {
      await _controller.upload();
    } on Exception {
      if (mounted) setState(() => _failedMutation = ReceiptAction.upload);
      return;
    }
    if (!mounted) return;
    if (_page == _ReceiptPage.replace) {
      _viewReceipt();
    } else {
      setState(() => _page = _ReceiptPage.attached);
    }
    widget.onChanged?.call(_controller.receipt);
  }

  Future<void> _delete() async {
    if (_controller.action != null) return;
    setState(() => _failedMutation = null);
    try {
      await _controller.delete();
    } on Exception {
      if (mounted) setState(() => _failedMutation = ReceiptAction.delete);
      return;
    }
    if (!mounted) return;
    setState(() {
      _page = _ReceiptPage.add;
      _download = null;
    });
    widget.onChanged?.call(null);
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить фото чека?'),
        content: const Text(
          'Фото больше не будет доступно участникам поездки.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) await _delete();
  }

  void _cancelReplacement() {
    _controller.clearSelection();
    setState(() {
      _page = _ReceiptPage.view;
      _pickError = null;
      _failedMutation = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dates = MaterialLocalizations.of(context);
    final subtitle = [
      if (widget.expenseDate case final date?) dates.formatShortMonthDay(date),
      ?widget.expenseTitle,
    ].join(' · ');
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final canLeave = !_mutating && !_picking;
        final replacing = _page == _ReceiptPage.replace;
        return PopScope(
          canPop: canLeave && !replacing,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && canLeave && replacing) _cancelReplacement();
          },
          child: Scaffold(
            backgroundColor: _background,
            appBar: AppBar(
              backgroundColor: _background,
              scrolledUnderElevation: 0,
              leadingWidth: 64,
              leading: Padding(
                padding: const EdgeInsets.only(left: 16),
                child: IconButton(
                  style: IconButton.styleFrom(backgroundColor: Colors.white),
                  tooltip: dates.backButtonTooltip,
                  onPressed: canLeave ? Navigator.of(context).maybePop : null,
                  icon: const BackButtonIcon(),
                ),
              ),
              titleSpacing: 0,
              title: Text(switch (_page) {
                _ReceiptPage.add || _ReceiptPage.attached => 'Добавить чек',
                _ReceiptPage.view => 'Чек',
                _ReceiptPage.replace => 'Заменить чек',
              }, style: theme.textTheme.headlineSmall),
              actions: [
                if (_page == _ReceiptPage.view && _controller.canEdit)
                  PopupMenuButton<_ReceiptMenuAction>(
                    tooltip: 'Действия с чеком',
                    enabled: _controller.action == null,
                    onSelected: (action) {
                      switch (action) {
                        case _ReceiptMenuAction.replace:
                          setState(() {
                            _page = _ReceiptPage.replace;
                            _failedMutation = null;
                          });
                        case _ReceiptMenuAction.delete:
                          _confirmDelete();
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: _ReceiptMenuAction.replace,
                        child: Text('Заменить фото'),
                      ),
                      PopupMenuItem(
                        value: _ReceiptMenuAction.delete,
                        child: Text('Удалить фото'),
                      ),
                    ],
                  ),
              ],
            ),
            body: SafeArea(
              top: false,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: switch (_page) {
                  _ReceiptPage.add || _ReceiptPage.replace => _editContent(),
                  _ReceiptPage.attached => [
                    DecoratedBox(
                      decoration: const BoxDecoration(
                        color: _cardColor,
                        borderRadius: buttonRadius,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Фото чека добавлено',
                              style: theme.textTheme.labelLarge,
                            ),
                            if (widget.expenseTitle case final title?)
                              Text(title, style: theme.textTheme.bodySmall),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: _viewReceipt,
                      child: const Text('Открыть чек'),
                    ),
                  ],
                  _ReceiptPage.view => [
                    if (subtitle.isNotEmpty) ...[
                      Text(subtitle, style: theme.textTheme.bodySmall),
                      const SizedBox(height: 24),
                    ],
                    _viewer(),
                    if (_controller.action == ReceiptAction.delete) ...[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(),
                      const Text('Удаляем фото…'),
                    ],
                    if (_failedMutation == ReceiptAction.delete) ...[
                      const SizedBox(height: 12),
                      _notice('Не удалось удалить фото чека.'),
                      FilledButton(
                        onPressed: _delete,
                        child: const Text('Повторить удаление'),
                      ),
                    ],
                  ],
                },
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _editContent() {
    if (!_controller.canEdit) return const [];
    final photo = _controller.selectedPhoto;
    final enabled = !_mutating && !_picking;
    return [
      if (photo != null) ...[
        _ReceiptImage(bytes: photo.bytes, label: 'Выбранное фото чека'),
        const SizedBox(height: 12),
      ],
      if (_pickError case final error?) _notice(error),
      if (_failedMutation == ReceiptAction.upload)
        _notice('Не удалось загрузить фото чека.'),
      if (_picking || _mutating) ...[
        const LinearProgressIndicator(),
        const SizedBox(height: 12),
      ],
      if (photo != null) ...[
        FilledButton(
          onPressed: enabled ? _upload : null,
          child: Text(switch (_controller.action) {
            ReceiptAction.upload => 'Загружаем фото…',
            _ when _failedMutation == ReceiptAction.upload => 'Повторить',
            _ => 'Сохранить фото',
          }),
        ),
        const SizedBox(height: 8),
      ],
      FilledButton(
        style: photo == null ? null : secondaryButtonStyle,
        onPressed: enabled ? _pickPhoto : null,
        child: Text(photo == null ? 'Прикрепить фото' : 'Выбрать другое фото'),
      ),
    ];
  }

  Widget _viewer() {
    return FutureBuilder<Uint8List>(
      future: _download,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final bytes = snapshot.data;
        if (bytes == null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _notice('Не удалось открыть фото чека.'),
              FilledButton(
                onPressed: _viewReceipt,
                child: const Text('Повторить'),
              ),
            ],
          );
        }
        return _ReceiptImage(
          bytes: bytes,
          label: 'Фото чека',
          onRetry: _viewReceipt,
        );
      },
    );
  }

  Widget _notice(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Semantics(
      liveRegion: true,
      child: Text(
        text,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );
}

class _ReceiptImage extends StatefulWidget {
  const _ReceiptImage({required this.bytes, required this.label, this.onRetry});

  final Uint8List bytes;
  final String label;
  final VoidCallback? onRetry;

  @override
  State<_ReceiptImage> createState() => _ReceiptImageState();
}

class _ReceiptImageState extends State<_ReceiptImage> {
  late MemoryImage _image = MemoryImage(widget.bytes);

  @override
  void didUpdateWidget(covariant _ReceiptImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.bytes, oldWidget.bytes)) {
      _image.evict();
      _image = MemoryImage(widget.bytes);
    }
  }

  @override
  void dispose() {
    _image.evict();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: cardRadius,
    child: ColoredBox(
      color: Colors.white,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: Image(
          image: _image,
          semanticLabel: widget.label,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Не удалось показать фото чека.'),
              ),
              if (widget.onRetry case final retry?)
                TextButton(onPressed: retry, child: const Text('Повторить')),
            ],
          ),
        ),
      ),
    ),
  );
}
