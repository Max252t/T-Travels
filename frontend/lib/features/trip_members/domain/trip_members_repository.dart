import 'dart:typed_data';

import 'trip_member.dart';

abstract interface class TripMembersRepository {
  Future<List<TripMember>> listMembers();
  Future<Map<String, int>> listBalances();
  Future<Uint8List?> getAvatar(TripMember member);
  Future<void> leave({required String idempotencyKey});
  Future<void> removeMember(String userId, {required String idempotencyKey});
}

class TripMembersRequestFailure implements Exception {
  const TripMembersRequestFailure(this.statusCode, {this.code});

  final int statusCode;
  final String? code;
}
