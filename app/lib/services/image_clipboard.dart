import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:image/image.dart' as img;

bool copyImageToClipboard(Uint8List bytes) {
  if (!Platform.isWindows) return false;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return false;
  return _windowsCopy(dibBytes(decoded), Uint8List.fromList(img.encodePng(decoded)));
}

Uint8List dibBytes(img.Image image) {
  final header = 40;
  final size = header + image.width * image.height * 4;
  final bytes = Uint8List(size);
  final data = ByteData.sublistView(bytes);
  data.setUint32(0, 40, Endian.little);
  data.setInt32(4, image.width, Endian.little);
  data.setInt32(8, -image.height, Endian.little);
  data.setUint16(12, 1, Endian.little);
  data.setUint16(14, 32, Endian.little);
  var offset = header;
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final pixel = image.getPixel(x, y);
      bytes[offset] = pixel.b.round().clamp(0, 255);
      bytes[offset + 1] = pixel.g.round().clamp(0, 255);
      bytes[offset + 2] = pixel.r.round().clamp(0, 255);
      bytes[offset + 3] = pixel.a.round().clamp(0, 255);
      offset += 4;
    }
  }
  return bytes;
}

bool _windowsCopy(Uint8List dib, Uint8List png) {
  final user32 = DynamicLibrary.open('user32.dll');
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  final openClipboard = user32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('OpenClipboard');
  final closeClipboard = user32.lookupFunction<Int32 Function(), int Function()>('CloseClipboard');
  final emptyClipboard = user32.lookupFunction<Int32 Function(), int Function()>('EmptyClipboard');
  final setClipboardData = user32.lookupFunction<IntPtr Function(Uint32, IntPtr), int Function(int, int)>('SetClipboardData');
  final registerFormat = user32.lookupFunction<Uint32 Function(Pointer<Utf16>), int Function(Pointer<Utf16>)>('RegisterClipboardFormatW');
  final globalAlloc = kernel32.lookupFunction<IntPtr Function(Uint32, IntPtr), int Function(int, int)>('GlobalAlloc');
  final globalLock = kernel32.lookupFunction<Pointer<Uint8> Function(IntPtr), Pointer<Uint8> Function(int)>('GlobalLock');
  final globalUnlock = kernel32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('GlobalUnlock');
  final globalFree = kernel32.lookupFunction<IntPtr Function(IntPtr), int Function(int)>('GlobalFree');

  int alloc(Uint8List data) {
    final mem = globalAlloc(0x0002, data.length);
    if (mem == 0) return 0;
    final ptr = globalLock(mem);
    if (ptr == nullptr) {
      globalFree(mem);
      return 0;
    }
    ptr.asTypedList(data.length).setAll(0, data);
    globalUnlock(mem);
    return mem;
  }

  if (openClipboard(0) == 0) return false;
  try {
    emptyClipboard();
    var copied = false;
    final dibMem = alloc(dib);
    if (dibMem != 0) {
      if (setClipboardData(8, dibMem) != 0) {
        copied = true;
      } else {
        globalFree(dibMem);
      }
    }
    final name = 'PNG'.toNativeUtf16();
    try {
      final format = registerFormat(name);
      final pngMem = alloc(png);
      if (format != 0 && pngMem != 0) {
        if (setClipboardData(format, pngMem) != 0) {
          copied = true;
        } else {
          globalFree(pngMem);
        }
      } else if (pngMem != 0) {
        globalFree(pngMem);
      }
    } finally {
      malloc.free(name);
    }
    return copied;
  } finally {
    closeClipboard();
  }
}
