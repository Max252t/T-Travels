import 'package:flutter/foundation.dart';

import '../domain/trip_member.dart';
import '../domain/trip_members_repository.dart';
import 'trip_membership_actions.dart';

class TripMembersController extends ChangeNotifier {
  TripMembersController(this.repository)
    : _actions = TripMembershipActions(repository);

  final TripMembersRepository repository;
  final TripMembershipActions _actions;

  List<TripMember>? _members;
  List<TripMember>? get members => _members;
  bool _loading = false;
  bool get loading => _loading;
  bool _loadFailed = false;
  bool get loadFailed => _loadFailed;
  bool _changingMembership = false;
  bool get changingMembership => _changingMembership;

  int _readGeneration = 0;
  bool _disposed = false;

  Future<void> refresh() async {
    if (_disposed) return;
    final generation = ++_readGeneration;
    _loading = true;
    _loadFailed = false;
    notifyListeners();

    try {
      final members = await repository.listMembers();
      if (_isCurrentRead(generation)) _members = members;
    } catch (_) {
      if (_isCurrentRead(generation)) _loadFailed = true;
    } finally {
      if (_isCurrentRead(generation)) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> leave() => _changeMembership(_actions.leave);

  Future<void> removeMember(String userId) => _changeMembership(() async {
    await _actions.removeMember(userId);
    _members = _members?.where((member) => member.userId != userId).toList();
    await refresh();
  });

  Future<void> _changeMembership(Future<void> Function() action) async {
    if (_changingMembership || _disposed) {
      throw StateError('Cannot start a membership operation');
    }
    _changingMembership = true;
    notifyListeners();
    try {
      await action();
    } finally {
      _changingMembership = false;
      if (!_disposed) notifyListeners();
    }
  }

  bool _isCurrentRead(int generation) =>
      !_disposed && generation == _readGeneration;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
