import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/api_scope.dart';
import '../../../app/app_theme.dart';
import '../../notifications/data/http_notifications_repository.dart';
import '../../notifications/presentation/notifications_screen.dart';
import '../../trip_members/presentation/trip_members_screen.dart';
import '../domain/trip.dart';
import '../domain/trips_repository.dart';
import 'trip_catalog.dart';
import 'trip_details_screen.dart';
import 'trip_widgets.dart';

class TripsScreen extends StatefulWidget {
  const TripsScreen({
    super.key,
    required this.repository,
    this.currentUserId,
    this.onSignOut,
    this.imagePicker,
    this.catalog,
    this.onNotifications,
    this.onOpenTrip,
    this.onJoinByCode,
    this.knownUserNames = const {},
  });

  final TripsRepository repository;
  final String? currentUserId;
  final VoidCallback? onSignOut;
  final ImagePicker? imagePicker;
  final TripCatalog? catalog;
  final VoidCallback? onNotifications;
  final ValueChanged<Trip>? onOpenTrip;
  final VoidCallback? onJoinByCode;
  final Map<String, String> knownUserNames;

  @override
  State<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends State<TripsScreen> {
  late final _catalog = widget.catalog ?? TripCatalog(widget.repository);
  HttpNotificationsRepository? _notifications;

  @override
  void initState() {
    super.initState();
    if (widget.catalog == null) _catalog.refresh();
  }

  @override
  void dispose() {
    if (widget.catalog == null) _catalog.dispose();
    super.dispose();
  }

  Future<void> _openCreate({bool startOver = false}) => _catalog.openCreate(
    context,
    startOver: startOver,
    imagePicker: widget.imagePicker,
  );

  void _openNotifications() {
    final api = ApiScope.of(context);
    final repository = _notifications ??= HttpNotificationsRepository(
      api.client,
      api.baseUri,
    );
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => NotificationsScreen(
          repository: repository,
          tripNames: {
            for (final trip in _catalog.trips) trip.id: trip.details.name,
          },
          userNames: widget.knownUserNames,
        ),
      ),
    );
  }

  Future<void> _openTrip(Trip trip) async {
    _catalog.select(trip);
    final result = await Navigator.of(context).push<TripMembersResult>(
      MaterialPageRoute(
        builder: (_) => TripDetailsScreen(
          repository: widget.repository,
          tripId: trip.id,
          currentUserId: widget.currentUserId,
        ),
      ),
    );
    if (mounted && result == TripMembersResult.left) {
      await _catalog.removeAndRefresh(trip.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.headlineSmall;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 80,
        titleSpacing: 16,
        backgroundColor: Colors.white,
        scrolledUnderElevation: 0,
        title: Text('Мои поездки', style: style?.copyWith(fontSize: 27)),
        actions: [
          IconButton(
            tooltip: 'Уведомления',
            onPressed: widget.onNotifications ?? _openNotifications,
            icon: const Icon(Icons.notifications_outlined),
          ),
          if (widget.onSignOut case final signOut?)
            IconButton(
              tooltip: 'Выйти из аккаунта',
              onPressed: signOut,
              icon: const Icon(Icons.logout),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: _catalog,
          builder: (context, _) => _catalog.loading && _catalog.trips.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _catalog.refresh,
                  child: _buildList(),
                ),
        ),
      ),
    );
  }

  Widget _buildList() {
    final showEmpty = _catalog.trips.isEmpty && !_catalog.failed;
    return ColoredBox(
      color: _catalog.trips.isEmpty ? Colors.white : const Color(0xFFF6F8FB),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, showEmpty ? 25 : 14, 16, 24),
        itemCount: _catalog.trips.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 14),
        itemBuilder: (context, index) {
          if (index == _catalog.trips.length) {
            return showEmpty ? _buildEmpty() : _buildActions();
          }
          final trip = _catalog.trips[index];
          return _TripCard(
            key: ValueKey((trip.id, _catalog.coverRevision)),
            repository: widget.repository,
            trip: trip,
            onTap: () => (widget.onOpenTrip ?? _openTrip)(trip),
          );
        },
      ),
    );
  }

  Widget _buildEmpty() {
    final text = Theme.of(context).textTheme;
    return TripSurface(
      padding: const EdgeInsets.fromLTRB(18, 17, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            'Пока нет поездок',
            style: text.headlineSmall?.copyWith(fontSize: 21),
          ),
          Text(
            widget.onJoinByCode == null
                ? 'Создайте свою первую поездку.'
                : 'Создайте поездку или присоединитесь по коду приглашения.',
            style: text.bodySmall,
          ),
          _createActions(compact: true),
        ],
      ),
    );
  }

  Widget _buildActions() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 14,
    children: [
      if (_catalog.failed)
        TripLoadError(
          message: 'Не удалось загрузить поездки',
          onRetry: _catalog.refresh,
        )
      else if (_catalog.moreFailed)
        TripLoadError(
          message: 'Не удалось загрузить следующие поездки',
          onRetry: _catalog.loadMore,
        )
      else if (_catalog.loadingMore || _catalog.loading)
        const Center(child: CircularProgressIndicator())
      else if (_catalog.hasMore)
        FilledButton(
          style: secondaryButtonStyle,
          onPressed: _catalog.loadMore,
          child: const Text('Загрузить ещё'),
        ),
      _createActions(),
    ],
  );

  Widget _createActions({bool compact = false}) {
    final hasPendingCreation = _catalog.hasPendingCreation;
    return Column(
      crossAxisAlignment: compact
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: compact ? const Size(178, 44) : const Size(0, 48),
          ),
          onPressed: _openCreate,
          child: Text(
            hasPendingCreation ? 'Продолжить создание' : 'Создать поездку',
          ),
        ),
        if (hasPendingCreation)
          FilledButton(
            style: secondaryButtonStyle,
            onPressed: () => _openCreate(startOver: true),
            child: const Text('Начать заново'),
          ),
        if (widget.onJoinByCode case final onJoinByCode?)
          FilledButton(
            style: secondaryButtonStyle,
            onPressed: onJoinByCode,
            child: const Text('Вступить по коду'),
          ),
      ],
    );
  }
}

class _TripCard extends StatelessWidget {
  const _TripCard({
    super.key,
    required this.repository,
    required this.trip,
    required this.onTap,
  });

  final TripsRepository repository;
  final Trip trip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final details = trip.details;
    final text = Theme.of(context).textTheme;
    final status = tripStatus(details);
    const chevron = Image(
      image: AssetImage('assets/trips/open_trip.png'),
      width: 18,
      height: 18,
      excludeFromSemantics: true,
    );
    return TripSurface(
      onTap: onTap,
      radius: trip.hasCover ? cardRadius : fieldRadius,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (trip.hasCover)
            Stack(
              children: [
                TripCoverImage(
                  repository: repository,
                  tripId: trip.id,
                  height: 198,
                ),
                Positioned(
                  top: 12,
                  left: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: status == 'В поездке'
                          ? const Color(0xFFEAF6EE)
                          : tripBlueSurface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(
                        '● $status',
                        style: text.labelMedium?.copyWith(
                          fontSize: 11,
                          color: status == 'В поездке'
                              ? const Color(0xFF22623E)
                              : tripBlueText,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              spacing: 12,
              children: [
                if (!trip.hasCover)
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: tripBlueSurface,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Text(
                      details.name.characters.take(2).toString().toUpperCase(),
                      style: text.labelMedium?.copyWith(color: tripBlueText),
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: trip.hasCover ? 6 : 3,
                    children: [
                      Text(
                        details.name,
                        style: trip.hasCover
                            ? text.titleMedium
                            : text.labelLarge,
                      ),
                      Text(
                        '${tripDateRange(context, details)} · ${trip.hasCover ? details.destination : status}',
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
                chevron,
              ],
            ),
          ),
        ],
      ),
    );
  }
}
