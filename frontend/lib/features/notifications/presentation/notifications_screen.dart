import 'package:flutter/material.dart';

import '../../../app/app_theme.dart';
import '../../trips/presentation/trip_widgets.dart';
import '../domain/notifications_repository.dart';
import '../domain/trip_notification.dart';

enum _Page { first, next, loaded }

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    super.key,
    required this.repository,
    required this.tripNames,
    required this.userNames,
  });

  final NotificationsRepository repository;
  final Map<String, String> tripNames;
  final Map<String, String> userNames;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  static const _pageSize = 20;

  List<TripNotification> _items = [];
  int _nextOffset = 0;
  bool _hasMore = false;
  bool _writing = false;
  _Page? _loading;
  _Page? _failedPage;
  String? _failedNotificationId;

  bool get _busy => _writing || _loading != null;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() => _loadPage(_Page.first);

  Future<void> _loadPage(_Page page) async {
    if (_busy) return;
    final offset = page == _Page.next ? _nextOffset : 0;
    final endOffset = page == _Page.loaded ? _nextOffset : offset + _pageSize;
    setState(() {
      _loading = page;
      _failedPage = null;
    });
    try {
      final items = <TripNotification>[];
      var hasMore = false;
      do {
        final batch = await widget.repository.listNotifications(
          limit: _pageSize,
          offset: offset + items.length,
        );
        if (!mounted) return;
        items.addAll(batch);
        hasMore = batch.length == _pageSize;
      } while (hasMore && offset + items.length < endOffset);

      setState(() {
        final fetched = {for (final item in items) item.id: item};
        _items = switch (page) {
          _Page.first => items,
          _Page.next => {
            for (final item in _items) item.id: item,
            ...fetched,
          }.values.toList(),
          _Page.loaded => [
            ...fetched.values,
            // New arrivals can push older cards beyond the fetched window.
            if (hasMore)
              for (final item in _items)
                if (!fetched.containsKey(item.id)) item,
          ],
        };
        _nextOffset = offset + items.length;
        _hasMore = hasMore;
        _loading = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failedPage = page;
        _loading = null;
      });
    }
  }

  Future<void> _markRead({String? id}) async {
    if (_busy) return;
    setState(() {
      _writing = true;
      _failedNotificationId = null;
    });
    try {
      if (id == null) {
        await widget.repository.markAllRead();
      } else {
        await widget.repository.markRead(id);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _writing = false;
        _failedNotificationId = id;
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _writing = false;
      if (id != null) {
        _items = [
          for (final item in _items) item.id == id ? item.asRead() : item,
        ];
      }
    });
    await _loadPage(_Page.loaded);
  }

  @override
  Widget build(BuildContext context) {
    final pendingReadAll = widget.repository.hasPendingReadAll;
    return Scaffold(
      appBar: const TripAppBar('Уведомления'),
      body: SafeArea(
        top: false,
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            itemCount: _items.length + 1,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) => index == _items.length
                ? _buildListStatus()
                : _buildNotification(_items[index]),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            if (pendingReadAll && !_writing)
              _writeError(
                'Не удалось подтвердить, что все уведомления прочитаны',
              ),
            FilledButton(
              onPressed:
                  !_busy &&
                      (pendingReadAll ||
                          _hasMore ||
                          _items.any((item) => !item.isRead))
                  ? _markRead
                  : null,
              child: Text(
                pendingReadAll ? 'Повторить «Прочитать все»' : 'Прочитать все',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListStatus() {
    if (_loading != null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_failedPage case final page?) {
      return TripLoadError(
        message: switch (page) {
          _Page.first => 'Не удалось загрузить уведомления',
          _Page.next => 'Не удалось загрузить следующие уведомления',
          _Page.loaded => 'Не удалось обновить уведомления',
        },
        onRetry: () => _loadPage(page),
      );
    }
    if (_hasMore) {
      return FilledButton(
        style: secondaryButtonStyle,
        onPressed: _busy ? null : () => _loadPage(_Page.next),
        child: const Text('Загрузить ещё'),
      );
    }
    if (_items.isEmpty) {
      return const TripSurface(
        padding: EdgeInsets.all(18),
        child: Text('Пока нет уведомлений'),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _buildNotification(TripNotification item) {
    final theme = Theme.of(context);
    final strings = MaterialLocalizations.of(context);
    final created = item.createdAt.toLocal();
    final date = strings.formatShortDate(created);
    final time = strings.formatTimeOfDay(TimeOfDay.fromDateTime(created));
    final details = [
      ?widget.tripNames[item.tripId],
      ?widget.userNames[item.actorId],
      '$date, $time',
      item.isRead ? 'Прочитано' : 'Новое',
    ];
    return TripSurface(
      key: ValueKey(item.id),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Text(
            _eventLabel(item.eventType),
            style: item.isRead
                ? theme.textTheme.bodyLarge
                : theme.textTheme.titleMedium,
          ),
          Text(details.join(' · '), style: theme.textTheme.bodySmall),
          if (!item.isRead) ...[
            if (_failedNotificationId == item.id)
              _writeError('Не удалось отметить уведомление прочитанным'),
            TextButton(
              onPressed: _busy ? null : () => _markRead(id: item.id),
              child: Text(
                _failedNotificationId == item.id
                    ? 'Повторить отметку'
                    : 'Отметить прочитанным',
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _writeError(String message) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );

  String _eventLabel(String type) => switch (type) {
    'member_joined' => 'Участник присоединился к поездке',
    'member_left' => 'Участник покинул поездку',
    'expense_created' => 'Добавлен расход',
    'expense_updated' => 'Изменён расход',
    'expense_deleted' => 'Удалён расход',
    'expense_disputed' => 'Расход оспорен',
    'dispute_resolved' => 'Спор по расходу решён',
    'settlement_completed' => 'Долг погашен',
    _ => 'Новое событие в поездке',
  };
}
