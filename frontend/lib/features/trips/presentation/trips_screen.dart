import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/api_scope.dart';
import '../../../app/app_theme.dart';
import '../../notifications/data/http_notifications_repository.dart';
import '../../notifications/presentation/notifications_screen.dart';
import '../domain/trip.dart';
import '../domain/trip_creation_draft.dart';
import '../domain/trips_repository.dart';
import 'create_trip_screen.dart';
import 'trip_details_screen.dart';
import 'trip_widgets.dart';

class TripsScreen extends StatefulWidget {
  const TripsScreen({
    super.key,
    required this.repository,
    this.currentUserId,
    this.onSignOut,
    this.imagePicker,
    this.knownUserNames = const {},
  });

  final TripsRepository repository;
  final String? currentUserId;
  final VoidCallback? onSignOut;
  final ImagePicker? imagePicker;
  final Map<String, String> knownUserNames;

  @override
  State<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends State<TripsScreen> {
  static const _pageSize = 20;

  List<Trip> _trips = [];
  TripCreationDraft _draft = TripCreationDraft();
  HttpNotificationsRepository? _notifications;
  int _nextOffset = 0;
  int _generation = 0;
  int _coverRevision = 0;
  bool _hasMore = false;
  bool _loadingFirstPage = false;
  bool _loadingMore = false;
  bool _firstPageFailed = false;
  bool _moreFailed = false;

  @override
  void initState() {
    super.initState();
    _loadFirstPage();
  }

  Future<void> _loadFirstPage() async {
    final generation = ++_generation;
    setState(() {
      _loadingFirstPage = true;
      _loadingMore = false;
      _firstPageFailed = false;
      _moreFailed = false;
    });
    try {
      final page = await widget.repository.listTrips(
        limit: _pageSize,
        offset: 0,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _trips = page;
        _coverRevision++;
        _nextOffset = page.length;
        _hasMore = page.length == _pageSize;
        _loadingFirstPage = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _firstPageFailed = true;
        _loadingFirstPage = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingFirstPage || _loadingMore || _firstPageFailed || !_hasMore) {
      return;
    }
    final generation = _generation;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    try {
      final page = await widget.repository.listTrips(
        limit: _pageSize,
        offset: _nextOffset,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _trips = {
          for (final trip in [..._trips, ...page]) trip.id: trip,
        }.values.toList();
        _nextOffset += page.length;
        _hasMore = page.length == _pageSize;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _moreFailed = true;
        _loadingMore = false;
      });
    }
  }

  Future<void> _openCreate({bool startOver = false}) async {
    if (startOver) _draft = TripCreationDraft();
    Trip? created;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CreateTripScreen(
          repository: widget.repository,
          draft: _draft,
          imagePicker: widget.imagePicker,
          onCreated: (trip) => created = trip,
        ),
      ),
    );
    if (!mounted) return;
    final trip = created;
    if (trip != null) {
      setState(() {
        _draft = TripCreationDraft();
        _trips = [trip, ..._trips.where((existing) => existing.id != trip.id)];
      });
    }
    await _loadFirstPage();
  }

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
          tripNames: {for (final trip in _trips) trip.id: trip.details.name},
          userNames: widget.knownUserNames,
        ),
      ),
    );
  }

  void _openTrip(Trip trip) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => TripDetailsScreen(
        repository: widget.repository,
        tripId: trip.id,
        currentUserId: widget.currentUserId,
      ),
    ),
  );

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
            onPressed: _openNotifications,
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
        child: _loadingFirstPage && _trips.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(onRefresh: _loadFirstPage, child: _buildList()),
      ),
    );
  }

  Widget _buildList() {
    final showEmpty = _trips.isEmpty && !_firstPageFailed;
    return ColoredBox(
      color: _trips.isEmpty ? Colors.white : const Color(0xFFF6F8FB),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, showEmpty ? 25 : 14, 16, 24),
        itemCount: _trips.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 14),
        itemBuilder: (context, index) {
          if (index == _trips.length) {
            return showEmpty ? _buildEmpty() : _buildActions();
          }
          final trip = _trips[index];
          return _TripCard(
            key: ValueKey((trip.id, _coverRevision)),
            repository: widget.repository,
            trip: trip,
            onTap: () => _openTrip(trip),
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
          Text('Создайте свою первую поездку.', style: text.bodySmall),
          _createActions(compact: true),
        ],
      ),
    );
  }

  Widget _buildActions() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 14,
    children: [
      if (_firstPageFailed)
        TripLoadError(
          message: 'Не удалось загрузить поездки',
          onRetry: _loadFirstPage,
        )
      else if (_moreFailed)
        TripLoadError(
          message: 'Не удалось загрузить следующие поездки',
          onRetry: _loadMore,
        )
      else if (_loadingMore || _loadingFirstPage)
        const Center(child: CircularProgressIndicator())
      else if (_hasMore)
        FilledButton(
          style: secondaryButtonStyle,
          onPressed: _loadMore,
          child: const Text('Загрузить ещё'),
        ),
      _createActions(),
    ],
  );

  Widget _createActions({bool compact = false}) {
    final hasPendingCreation = _draft.details != null;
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
