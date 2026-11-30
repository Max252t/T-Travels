import 'package:uuid/uuid.dart';

import 'trip.dart';

typedef SelectedTripCover = ({TripCover cover, String key});

class TripCreationDraft {
  final _keys = <TripDetails, String>{};
  TripDetails? _details;
  SelectedTripCover? _cover;

  TripDetails? get details => _details;
  SelectedTripCover? get cover => _cover;

  String recordAttempt(TripDetails details, SelectedTripCover? cover) {
    _details = details;
    _cover = cover;
    return _keys.putIfAbsent(details, const Uuid().v4);
  }
}
