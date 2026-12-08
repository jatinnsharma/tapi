import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:latlong2/latlong.dart';

/// Where and when a photo was taken, from its EXIF metadata.
typedef PhotoFix = ({LatLng? at, DateTime? takenAt});

// EXIF tag ids.
const _gpsLatitudeRef = 0x0001;
const _gpsLatitude = 0x0002;
const _gpsLongitudeRef = 0x0003;
const _gpsLongitude = 0x0004;
const _dateTimeOriginal = 0x9003;
const _dateTime = 0x0132;

/// Reads a JPEG's GPS position and capture time. Null when it isn't a JPEG
/// or has no EXIF at all; either field is null when that part is missing.
PhotoFix? readPhotoFix(Uint8List bytes) {
  final img.ExifData? exif;
  try {
    exif = img.decodeJpgExif(bytes);
  } catch (_) {
    return null;
  }
  if (exif == null) return null;

  final gps = exif.gpsIfd;
  final lat = exifDegrees(
    _dms(gps[_gpsLatitude]),
    gps[_gpsLatitudeRef]?.toString(),
  );
  final lng = exifDegrees(
    _dms(gps[_gpsLongitude]),
    gps[_gpsLongitudeRef]?.toString(),
  );
  final taken =
      parseExifDateTime(exif.exifIfd[_dateTimeOriginal]?.toString()) ??
      parseExifDateTime(exif.imageIfd[_dateTime]?.toString());
  return (
    at: lat == null || lng == null || (lat == 0 && lng == 0)
        ? null
        : LatLng(lat, lng),
    takenAt: taken,
  );
}

List<double>? _dms(img.IfdValue? value) {
  if (value == null || value.length < 3) return null;
  return [value.toDouble(0), value.toDouble(1), value.toDouble(2)];
}

/// Degrees from EXIF degrees, minutes, seconds and an N/S/E/W reference.
double? exifDegrees(List<double>? dms, String? ref) {
  if (dms == null || dms.length < 3) return null;
  final degrees = dms[0] + dms[1] / 60 + dms[2] / 3600;
  if (degrees.isNaN || degrees.isInfinite) return null;
  final sign = switch (ref?.trim().toUpperCase()) {
    'S' || 'W' => -1,
    _ => 1,
  };
  return degrees * sign;
}

/// "2026:11:24 18:42:05" (EXIF's format, local time) → a DateTime.
DateTime? parseExifDateTime(String? value) {
  final match = RegExp(
    r'^(\d{4}):(\d{2}):(\d{2}) (\d{2}):(\d{2}):(\d{2})',
  ).firstMatch(value?.trim() ?? '');
  if (match == null) return null;
  final parts = [for (var i = 1; i <= 6; i++) int.parse(match.group(i)!)];
  if (parts[0] < 1990 || parts[1] < 1 || parts[1] > 12 || parts[2] < 1) {
    return null;
  }
  return DateTime(parts[0], parts[1], parts[2], parts[3], parts[4], parts[5]);
}
