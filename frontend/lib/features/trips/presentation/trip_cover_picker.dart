import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';

import '../domain/trip.dart';

class TripCoverInputError implements Exception {
  const TripCoverInputError(this.message);

  final String message;
}

Future<TripCover?> pickTripCover(ImagePicker picker) async {
  final file = await picker.pickImage(
    source: ImageSource.gallery,
    maxWidth: 1920,
    maxHeight: 1920,
    imageQuality: 85,
  );
  if (file == null) return null;
  if (await file.length() > maxTripCoverBytes) {
    throw const TripCoverInputError('Фото должно весить до 2 МБ.');
  }
  final bytes = await file.readAsBytes();
  final contentType = lookupMimeType('', headerBytes: bytes);
  if (contentType != 'image/jpeg' && contentType != 'image/png') {
    throw const TripCoverInputError('Выберите фото в формате JPEG или PNG.');
  }
  return TripCover(
    bytes: bytes,
    filename: file.name,
    contentType: contentType!,
  );
}
