/// Replaces unpaired UTF-16 surrogates so titles from feeds can be hashed
/// and drawn. A lone surrogate makes `utf8.encode` and Flutter text throw
/// "string is not well-formed UTF-16".
String wellFormed(String value) {
  final units = value.codeUnits;
  var broken = false;
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    final high = unit >= 0xD800 && unit <= 0xDBFF;
    final low = unit >= 0xDC00 && unit <= 0xDFFF;
    if (low) {
      broken = true;
      break;
    }
    if (!high) continue;
    final next = i + 1 < units.length ? units[i + 1] : 0;
    if (next < 0xDC00 || next > 0xDFFF) {
      broken = true;
      break;
    }
    i++;
  }
  if (!broken) return value;
  final out = StringBuffer();
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    final high = unit >= 0xD800 && unit <= 0xDBFF;
    final low = unit >= 0xDC00 && unit <= 0xDFFF;
    if (high) {
      final next = i + 1 < units.length ? units[i + 1] : 0;
      if (next >= 0xDC00 && next <= 0xDFFF) {
        out.writeCharCode(unit);
        out.writeCharCode(next);
        i++;
      } else {
        out.write('\uFFFD');
      }
      continue;
    }
    out.writeCharCode(low ? 0xFFFD : unit);
  }
  return out.toString();
}
