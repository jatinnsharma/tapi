import 'dart:typed_data';

/// A copy of a JPEG with the place it was taken removed, and nothing else
/// changed: no re-encoding, so it's instant and full quality, and the
/// photo still shows the right way up (the orientation tag stays).
///
/// - The EXIF GPS block is emptied (its entries and values zeroed).
/// - XMP blocks are dropped (they can repeat the GPS position).
///
/// Returns [bytes] itself when there's no location to remove, and null
/// when it isn't a JPEG this can read (the caller decides what to do).
Uint8List? withoutLocation(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return null;
  final out = BytesBuilder(copy: false)..add(bytes.sublist(0, 2));
  var changed = false;
  var i = 2;
  while (i + 4 <= bytes.length) {
    if (bytes[i] != 0xFF) return null;
    final marker = bytes[i + 1];
    // Start of scan: the image data follows; copy the rest as it is.
    if (marker == 0xDA) break;
    // Markers without a length.
    if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
      out.add(bytes.sublist(i, i + 2));
      i += 2;
      continue;
    }
    final length = (bytes[i + 2] << 8) | bytes[i + 3];
    final end = i + 2 + length;
    if (length < 2 || end > bytes.length) return null;
    final segment = Uint8List.fromList(bytes.sublist(i, end));
    if (marker == 0xE1 && _startsWith(segment, 4, _xmp)) {
      changed = true; // drop it
    } else {
      if (marker == 0xE1 &&
          _startsWith(segment, 4, _exif) &&
          _clearGps(segment, 10)) {
        changed = true;
      }
      out.add(segment);
    }
    i = end;
  }
  if (!changed) return bytes;
  out.add(bytes.sublist(i));
  return out.takeBytes();
}

const _exif = [0x45, 0x78, 0x69, 0x66, 0x00, 0x00]; // "Exif\0\0"
final _xmp = 'http://ns.adobe.com/xap/1.0/'.codeUnits;

bool _startsWith(Uint8List b, int at, List<int> prefix) {
  if (b.length < at + prefix.length) return false;
  for (var k = 0; k < prefix.length; k++) {
    if (b[at + k] != prefix[k]) return false;
  }
  return true;
}

/// Bytes per value for each TIFF type.
const _typeSize = {1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 6: 1, 7: 1, 8: 2, 9: 4, 10: 8, 11: 4, 12: 8};

/// Empties the GPS IFD of the TIFF block starting at [tiff] in [seg].
/// True when there was one.
bool _clearGps(Uint8List seg, int tiff) {
  if (seg.length < tiff + 8) return false;
  final little = seg[tiff] == 0x49 && seg[tiff + 1] == 0x49; // "II"
  final big = seg[tiff] == 0x4D && seg[tiff + 1] == 0x4D; // "MM"
  if (!little && !big) return false;
  final view = ByteData.sublistView(seg);
  final endian = little ? Endian.little : Endian.big;
  int u16(int at) => view.getUint16(at, endian);
  int u32(int at) => view.getUint32(at, endian);
  bool inside(int at, int n) => at >= 0 && at + n <= seg.length;

  final ifd0 = tiff + u32(tiff + 4);
  if (!inside(ifd0, 2)) return false;
  final count0 = u16(ifd0);
  int? gps;
  for (var e = 0; e < count0; e++) {
    final entry = ifd0 + 2 + e * 12;
    if (!inside(entry, 12)) return false;
    if (u16(entry) == 0x8825) gps = tiff + u32(entry + 8);
  }
  if (gps == null || !inside(gps, 2)) return false;
  final count = u16(gps);
  for (var e = 0; e < count; e++) {
    final entry = gps + 2 + e * 12;
    if (!inside(entry, 12)) break;
    final size = (_typeSize[u16(entry + 2)] ?? 1) * u32(entry + 4);
    if (size > 4) {
      final at = tiff + u32(entry + 8);
      if (inside(at, size)) seg.fillRange(at, at + size, 0);
    }
    seg.fillRange(entry, entry + 12, 0);
  }
  view.setUint16(gps, 0, endian);
  return true;
}
