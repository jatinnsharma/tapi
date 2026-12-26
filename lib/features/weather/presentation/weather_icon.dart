import 'package:flutter/material.dart';

import '../domain/weather_model.dart';

/// The picture for a weather code: sun, cloud, fog, rain, snow or storm.
IconData weatherIcon(int code) {
  if (code == 0) return Icons.wb_sunny_outlined;
  if (code <= 3) return Icons.wb_cloudy_outlined;
  if (code == 45 || code == 48) return Icons.foggy;
  if (code >= 95) return Icons.thunderstorm_outlined;
  if (isSnowCode(code)) return Icons.ac_unit;
  return Icons.water_drop_outlined;
}
