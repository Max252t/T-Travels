import 'dart:typed_data';

import '../../../core/ruble_amount.dart';

typedef TripDetails = ({
  String name,
  String destination,
  DateTime startDate,
  DateTime endDate,
  int budgetKopecks,
});

class Trip {
  const Trip({
    required this.id,
    required this.details,
    required this.currency,
    required this.role,
    required this.hasCover,
  });

  final String id;
  final TripDetails details;
  final String currency;
  final String role;
  final bool hasCover;
}

class TripCover {
  const TripCover({
    required this.bytes,
    required this.filename,
    required this.contentType,
  });

  final Uint8List bytes;
  final String filename;
  final String contentType;
}

const maxTripBudgetKopecks = maxRubleAmountKopecks;
const maxTripCoverBytes = 2 * 1024 * 1024;

int? parseTripBudget(String input) => parseRubleAmount(input);
