import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'invitation_qr_camera.dart';

typedef InvitationQrScanResult = ({String? code});

const _background = Color(0xFF0B1018);
const _panel = Color(0xFF161E2C);
const _control = Color(0xFF242F41);
const _light = Color(0xFFEDF4FF);
const _muted = Color(0xFFCAD6EA);
const _helpTitle = 'Что можно сканировать?';

class InvitationQrScanScreen extends StatefulWidget {
  const InvitationQrScanScreen({super.key});

  @override
  State<InvitationQrScanScreen> createState() => _InvitationQrScanScreenState();
}

class _InvitationQrScanScreenState extends State<InvitationQrScanScreen>
    with WidgetsBindingObserver {
  final _camera = MobileScannerController(
    autoStart: false,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _invalid = false;
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // The preview is built during layout. Starting then would notify siblings
    // while Flutter is still laying them out.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_camera.start());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_camera.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final camera = _camera.value;
    if (!camera.hasCameraPermission || camera.isStarting || _finishing) return;
    if (state == AppLifecycleState.resumed) unawaited(_camera.start());
    if (state == AppLifecycleState.inactive) unawaited(_camera.stop());
  }

  bool get _canFinish =>
      !_finishing && ModalRoute.of(context)?.isCurrent == true;

  void _finish(InvitationQrScanResult? result) {
    if (!_canFinish) return;
    _finishing = true;
    Navigator.of(context).pop(result);
  }

  void _showInvalid() {
    if (_canFinish && !_invalid) setState(() => _invalid = true);
  }

  Future<void> _showHelp() => showModalBottomSheet<void>(
    context: context,
    backgroundColor: _panel,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    _helpTitle,
                    style: TextStyle(
                      color: _light,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  color: _light,
                  tooltip: 'Закрыть подсказку',
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const Text(
              'QR-код приглашения в поездку',
              style: TextStyle(color: _light, fontWeight: FontWeight.w700),
            ),
            const Text(
              'Код можно получить у организатора.',
              style: TextStyle(color: _muted),
            ),
            FilledButton(
              style: _darkButtonStyle,
              onPressed: () => Navigator.pop(context),
              child: const Text('Понятно'),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _background,
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 12, 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'QR-сканер',
                  style: TextStyle(color: _light, fontWeight: FontWeight.w700),
                ),
                IconButton.filled(
                  tooltip: 'Закрыть сканер',
                  style: _darkButtonStyle,
                  onPressed: () => _finish(null),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final side = math.min(
                  300.0,
                  math.min(
                    constraints.maxWidth * 0.78,
                    constraints.maxHeight * 0.72,
                  ),
                );
                final window = Rect.fromCenter(
                  center: constraints.biggest.center(Offset.zero),
                  width: side,
                  height: side,
                );
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    InvitationQrCamera(
                      controller: _camera,
                      scanWindow: window,
                      onCode: (code) => _finish((code: code)),
                      onInvalidCode: _showInvalid,
                      errorBuilder: (context, error) => Center(
                        child: Semantics(
                          liveRegion: true,
                          child: SizedBox(
                            width: window.width * 0.8,
                            child: Text(
                              switch (error) {
                                InvitationQrCameraError.permissionDenied =>
                                  'Нет доступа к камере. Введите код вручную.',
                                InvitationQrCameraError.unavailable => 'Не удалось включить камеру. Введите код вручную.',
                              },
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: _light),
                            ),
                          ),
                        ),
                      ),
                    ),
                    IgnorePointer(
                      child: CustomPaint(painter: _ScanGuide(window)),
                    ),
                    Positioned(
                      top: math.min(
                        window.bottom + 16,
                        constraints.maxHeight * 0.88,
                      ),
                      left: 36,
                      right: 36,
                      child: ValueListenableBuilder<MobileScannerState>(
                        valueListenable: _camera,
                        builder: (context, state, _) {
                          if (state.error != null) {
                            return const SizedBox.shrink();
                          }
                          return Semantics(
                            liveRegion: _invalid,
                            child: Text(
                              _invalid
                                  ? 'Это не QR-код приглашения. Попробуйте другой.'
                                  : 'Наведите камеру на QR-код приглашения',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: _invalid
                                    ? const Color(0xFFFFDD2D)
                                    : _light,
                                shadows: const [Shadow(blurRadius: 5)],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Expanded(
                  child: _ScannerAction(
                    label: 'Ввести код',
                    icon: Icons.keyboard_outlined,
                    onTap: () => _finish((code: null)),
                  ),
                ),
                const ExcludeSemantics(
                  child: CircleAvatar(
                    radius: 32,
                    backgroundColor: _light,
                    foregroundColor: _background,
                    child: Icon(Icons.qr_code_scanner),
                  ),
                ),
                Expanded(
                  child: ValueListenableBuilder<MobileScannerState>(
                    valueListenable: _camera,
                    builder: (context, state, _) => _ScannerAction(
                      label: 'Фонарь',
                      icon: state.torchState == TorchState.on
                          ? Icons.flashlight_on
                          : Icons.flashlight_off,
                      onTap:
                          state.isRunning &&
                              state.torchState != TorchState.unavailable
                          ? _camera.toggleTorch
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              (MediaQuery.sizeOf(context).height * 0.11).clamp(20, 94),
              16,
              20,
            ),
            child: FilledButton(
              style: _darkButtonStyle.copyWith(
                minimumSize: const WidgetStatePropertyAll(Size(258, 50)),
                shape: const WidgetStatePropertyAll(StadiumBorder()),
              ),
              onPressed: _showHelp,
              child: const Text(_helpTitle),
            ),
          ),
        ],
      ),
    ),
  );
}

final _darkButtonStyle = FilledButton.styleFrom(
  backgroundColor: _control,
  foregroundColor: _light,
  disabledBackgroundColor: _control,
  disabledForegroundColor: _muted,
);

class _ScannerAction extends StatelessWidget {
  const _ScannerAction({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: _control,
            foregroundColor: onTap == null ? _muted : _light,
            child: Icon(icon),
          ),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _muted),
          ),
        ],
      ),
    ),
  );
}

class _ScanGuide extends CustomPainter {
  const _ScanGuide(this.window);

  final Rect window;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = _muted
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final length = math.min(28.0, window.width / 4);
    final radius = length / 2;
    final corner = Path()
      ..moveTo(0, length)
      ..lineTo(0, radius)
      ..quadraticBezierTo(0, 0, radius, 0)
      ..lineTo(length, 0);
    for (final (point, dx, dy) in [
      (window.topLeft, 1.0, 1.0),
      (window.topRight, -1.0, 1.0),
      (window.bottomLeft, 1.0, -1.0),
      (window.bottomRight, -1.0, -1.0),
    ]) {
      canvas.save();
      canvas.translate(point.dx, point.dy);
      canvas.scale(dx, dy);
      canvas.drawPath(corner, pen);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ScanGuide oldDelegate) => window != oldDelegate.window;
}
