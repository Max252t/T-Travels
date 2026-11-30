import 'dart:typed_data';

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

const maxTripBudgetKopecks = 1000000000000;
const maxTripCoverBytes = 2 * 1024 * 1024;

int? parseTripBudget(String input) {
  final amount = input.trim().replaceAll(RegExp('[ \\u00a0\\u202f]'), '');
  final match = RegExp(r'^(\d+)(?:[,.](\d{1,2}))?$').firstMatch(amount);
  if (match == null) return null;

  final rubles = int.tryParse(match[1]!);
  if (rubles == null || rubles > maxTripBudgetKopecks ~/ 100) return null;

  final kopecks = int.parse((match[2] ?? '').padRight(2, '0'));
  final total = rubles * 100 + kopecks;
  return total <= maxTripBudgetKopecks ? total : null;
}
