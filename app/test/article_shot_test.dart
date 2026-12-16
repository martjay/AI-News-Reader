import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ai_news_reader/ui/article/article_shot.dart';

void main() {
  test('the copied picture stays 720 pixels wide', () {
    for (final height in [1200.0, 3000.0, 5000.0, 20000.0]) {
      final ratio = shotPixelRatio(Size(articleShotWidth, height));
      expect(articleShotWidth * ratio, articleShotWidth);
    }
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
