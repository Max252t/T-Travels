import 'trip_notification.dart';

abstract interface class NotificationsRepository {
  Future<List<TripNotification>> listNotifications({
    required int limit,
    required int offset,
  });

  Future<void> markRead(String id);

  bool get hasPendingReadAll;

  Future<void> markAllRead();
}
