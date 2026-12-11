import 'package:flutter/material.dart';

import '../../../app/api_scope.dart';
import '../../settlements/data/http_settlements_repository.dart';
import '../../settlements/presentation/settlements_screen.dart';
import '../../trips/domain/trip.dart';
import '../../trips/domain/trip_finance_drafts.dart';
import '../data/http_trip_members_repository.dart';
import 'trip_members_screen.dart';

Future<TripMembersResult?> openTripMembers(
  BuildContext context, {
  required Trip trip,
  required String currentUserId,
  TripFinanceDrafts? financeDrafts,
  Future<void> Function(BuildContext membersContext)? onInvite,
}) {
  final api = ApiScope.of(context);
  final repository = HttpTripMembersRepository(
    api.client,
    api.baseUri,
    trip.id,
  );
  return Navigator.of(context).push(
    MaterialPageRoute<TripMembersResult>(
      builder: (membersContext) => TripMembersScreen(
        repository: repository,
        tripName: trip.details.name,
        currentUserId: currentUserId,
        isOrganizer: trip.role == 'owner',
        onInvite: onInvite == null ? null : () => onInvite(membersContext),
        onOpenSettlements: () => Navigator.of(membersContext).push<void>(
          MaterialPageRoute(
            builder: (_) => SettlementsScreen(
              repository: HttpSettlementsRepository(
                api.client,
                api.baseUri,
                trip.id,
              ),
              tripName: trip.details.name,
              currentUserId: currentUserId,
              drafts: financeDrafts?.settlements,
            ),
          ),
        ),
      ),
    ),
  );
}
