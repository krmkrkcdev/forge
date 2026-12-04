import 'dart:typed_data';

/// Bir TrueType/OpenType yazı tipinin hangi karakterleri içerdiğini okur.
///
/// Yalnızca `cmap` tablosuna bakar (karakter → glif eşlemesi); dış araç
/// (fonttools vb.) gerektirmez. Desteklenen alt tablolar, yazı tiplerinin
/// neredeyse tamamının taşıdığı iki biçimdir: format 4 (BMP) ve format 12
/// (tam Unicode). Yazı tipi koleksiyonları (.ttc) desteklenmez.
///
/// [wanted] içinden yazı tipinde OLMAYAN kod noktalarını döndürür. Dosya
/// okunamıyor ya da biçim tanınmıyorsa `null` — "bilmiyorum", "eksik yok"
/// demek değildir.
Set<int>? missingCodepoints(Uint8List bytes, Iterable<int> wanted) {
  try {
    final data = ByteData.sublistView(bytes);
    final cmap = _findTable(data, 'cmap');
    if (cmap == null) return null;
    final lookup = _bestSubtable(data, cmap);
    if (lookup == null) return null;
    return {for (final c in wanted) if (!lookup(c)) c};
  } on RangeError {
    return null; // bozuk ya da kesik dosya
  }
}

typedef _Lookup = bool Function(int codepoint);

int? _findTable(ByteData d, String tag) {
  // sfnt sürümü: 0x00010000 (TrueType), 'OTTO' (CFF) ya da 'true'.
  final version = d.getUint32(0);
  if (version != 0x00010000 && version != 0x4F54544F && version != 0x74727565) return null;
  final numTables = d.getUint16(4);
  final want = tag.codeUnits;
  for (var i = 0; i < numTables; i++) {
    final rec = 12 + i * 16;
    var match = true;
    for (var k = 0; k < 4; k++) {
      if (d.getUint8(rec + k) != want[k]) {
        match = false;
        break;
      }
    }
    if (match) return d.getUint32(rec + 8);
  }
  return null;
}

_Lookup? _bestSubtable(ByteData d, int cmap) {
  final count = d.getUint16(cmap + 2);
  int? fmt12;
  int? fmt4;
  for (var i = 0; i < count; i++) {
    final rec = cmap + 4 + i * 8;
    final platform = d.getUint16(rec);
    final encoding = d.getUint16(rec + 2);
    final offset = cmap + d.getUint32(rec + 4);
    final format = d.getUint16(offset);
    final unicode = platform == 0 || (platform == 3 && (encoding == 1 || encoding == 10));
    if (!unicode) continue;
    if (format == 12) fmt12 ??= offset;
    if (format == 4) fmt4 ??= offset;
  }
  if (fmt12 != null) return _format12(d, fmt12);
  if (fmt4 != null) return _format4(d, fmt4);
  return null;
}

_Lookup _format12(ByteData d, int t) {
  final groups = d.getUint32(t + 12);
  return (c) {
    for (var i = 0; i < groups; i++) {
      final g = t + 16 + i * 12;
      final start = d.getUint32(g);
      final end = d.getUint32(g + 4);
      if (c >= start && c <= end) return d.getUint32(g + 8) + (c - start) != 0;
    }
    return false;
  };
}

_Lookup _format4(ByteData d, int t) {
  final segX2 = d.getUint16(t + 6);
  final ends = t + 14;
  final starts = ends + segX2 + 2; // +2: reservedPad
  final deltas = starts + segX2;
  final rangeOffsets = deltas + segX2;
  return (c) {
    if (c > 0xFFFF) return false;
    for (var i = 0; i < segX2 ~/ 2; i++) {
      final end = d.getUint16(ends + i * 2);
      if (c > end) continue;
      final start = d.getUint16(starts + i * 2);
      if (c < start) return false;
      final delta = d.getInt16(deltas + i * 2);
      final roAddr = rangeOffsets + i * 2;
      final ro = d.getUint16(roAddr);
      int glyph;
      if (ro == 0) {
        glyph = (c + delta) & 0xFFFF;
      } else {
        glyph = d.getUint16(roAddr + ro + (c - start) * 2);
        if (glyph != 0) glyph = (glyph + delta) & 0xFFFF;
      }
      return glyph != 0;
    }
    return false;
  };
}
