import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ai_news_reader/ui/article/article_shot.dart';

void main() {
  test('a short article keeps a sharp capture ratio', () {
    expect(shotPixelRatio(const Size(680, 1200)), 4);
  });

  test('a medium article stays at the doubled capture density', () {
    expect(shotPixelRatio(const Size(680, 3000)), 4);
  });

  test('a taller article keeps twice the previous width', () {
    final ratio = shotPixelRatio(const Size(680, 5000));
    expect(ratio, closeTo(16384 / 5000, 0.001));
    expect(680 * ratio, closeTo(680 * 8192 / 5000 * 2, 0.5));
  });

  test('a very long article stays inside the bitmap limit', () {
    final ratio = shotPixelRatio(const Size(680, 20000));
    expect(ratio, lessThan(4));
    expect(680 * ratio, lessThanOrEqualTo(16384));
    expect(20000 * ratio, lessThanOrEqualTo(16384));
  });

  test('an oversized png is reduced before it is copied', () {
    final source = img.Image(width: 40, height: 40);
    final png = Uint8List.fromList(img.encodePng(source));
    final fitted = limitShotPng(png, maxPixels: 100);
    final decoded = img.decodePng(fitted);
    expect(decoded, isNotNull);
    expect(decoded!.width * decoded.height, lessThanOrEqualTo(100));
  });
}
