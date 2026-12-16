import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:image/image.dart' as img;

/// Width of a copied article, in pixels. It does not follow the window.
const articleShotWidth = 720.0;

/// One pixel in the picture is one pixel of [articleShotWidth].
/// A taller page gets taller; the width stays put.
double shotPixelRatio(Size logical, {double preferred = 1}) {
  if (logical.width <= 0 || logical.height <= 0) return 1;
  return preferred;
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
