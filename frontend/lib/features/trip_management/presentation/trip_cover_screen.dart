import 'package:flutter/material.dart';

import '../../trips/domain/trip.dart';
import '../../trips/presentation/trip_widgets.dart';
import '../domain/trip_cover_change.dart';
import '../domain/trip_management_repository.dart';

class TripCoverScreen extends StatefulWidget {
  const TripCoverScreen({
    super.key,
    required this.repository,
    required this.tripName,
    required this.cover,
  });

  final TripManagementRepository repository;
  final String tripName;
  final TripCover? cover;

  @override
  State<TripCoverScreen> createState() => _TripCoverScreenState();
}

class _TripCoverScreenState extends State<TripCoverScreen> {
  late final _change = switch (widget.cover) {
    final cover? => TripCoverChange.replace(cover),
    null => TripCoverChange.delete(),
  };
  bool _saving = false;
  bool _failed = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      final result = await _change.save(widget.repository);
      if (mounted) Navigator.of(context).pop(result.trip);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cover = widget.cover;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: const Color(0xFFF6F7F8),
        appBar: TripAppBar('Обложка поездки', subtitle: widget.tripName),
        body: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (cover != null) ...[
                TripCoverPreview(cover: cover),
                const SizedBox(height: 10),
              ] else ...[
                const TripSurface(
                  padding: EdgeInsets.all(16),
                  child: Text('Удалить фото с обложки поездки?'),
                ),
                const SizedBox(height: 10),
              ],
              if (_failed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      'Не удалось подтвердить изменение обложки. Попробуйте ещё раз.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        cover == null ? 'Удалить фото' : 'Использовать фото',
                      ),
              ),
              if (cover == null)
                TextButton(
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  child: const Text('Отмена'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
