import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:image/image.dart' as img;

/// Rasterizes at 4x so a figure stays readable when the picture is enlarged.
/// The long-side cap scales with that density; a tall page is still reduced
/// before the bitmap gets too large to paste.
double shotPixelRatio(Size logical, {double preferred = 4, double maxSide = 16384}) {
  final longSide = math.max(logical.width, logical.height);
  if (longSide <= 0) return 1;
  final fitted = maxSide / longSide;
  if (fitted <= 0) return 1;
  return math.min(preferred, fitted);
}

Future<Uint8List?> captureBoundaryPng(RenderRepaintBoundary boundary) async {
  final size = boundary.size;
  if (size.isEmpty) return null;
  var ratio = shotPixelRatio(size);
  for (var attempt = 0; attempt < 3; attempt++) {
    try {
      final image = await boundary.toImage(pixelRatio: ratio);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) return null;
        return data.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } catch (_) {
      ratio *= 0.5;
      if (ratio < 0.2) return null;
    }
  }
  return null;
}

/// Shrinks a tall page so the uncompressed bitmap stays a reasonable paste.
/// The budget is four times the previous one, matching the doubled density.
Uint8List limitShotPng(Uint8List png, {int maxPixels = 2400 * 16000}) {
  final decoded = img.decodePng(png);
  if (decoded == null) return png;
  final pixels = decoded.width * decoded.height;
  if (pixels <= maxPixels || decoded.width <= 0 || decoded.height <= 0) return png;
  final scale = math.sqrt(maxPixels / pixels);
  final next = img.copyResize(
    decoded,
    width: math.max(1, (decoded.width * scale).round()),
    interpolation: img.Interpolation.linear,
  );
  return Uint8List.fromList(img.encodePng(next));
}
