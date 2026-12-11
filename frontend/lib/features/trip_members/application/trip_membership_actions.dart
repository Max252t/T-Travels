import 'package:uuid/uuid.dart';

import '../domain/trip_members_repository.dart';

class TripMembershipActions {
  TripMembershipActions(this._repository);

  final TripMembersRepository _repository;
  final _keys = <String?, String>{};

  Future<void> leave() =>
      _run(null, (key) => _repository.leave(idempotencyKey: key));

  Future<void> removeMember(String userId) => _run(
    userId,
    (key) => _repository.removeMember(userId, idempotencyKey: key),
  );

  Future<void> _run(
    String? userId,
    Future<void> Function(String) action,
  ) async {
    final key = _keys.putIfAbsent(userId, const Uuid().v4);
    try {
      await action(key);
      _keys.remove(userId);
    } on TripMembersRequestFailure catch (failure) {
      // Keep the key when the server might already have applied the operation.
      if (failure.code != null &&
          failure.statusCode != 408 &&
          failure.statusCode != 429) {
        _keys.remove(userId);
      }
      rethrow;
    }
  }
}
