import 'dart:io';

import 'package:flutter/material.dart';

class AppTokens {
  static const s4 = 4.0;
  static const s8 = 8.0;
  static const s10 = 10.0;
  static const s12 = 12.0;
  static const s16 = 16.0;
  static const s20 = 20.0;
  static const s24 = 24.0;
  static const s28 = 28.0;
  static const s32 = 32.0;
  static const s48 = 48.0;

  static const radius = 8.0;
  static const radiusSheet = 10.0;
  static const title = 22.0;
  static const display = 27.0;
  static const section = 16.0;
  static const body = 14.0;
  static const readerBody = 17.0;
  static const caption = 12.0;
  static const measure = 592.0;
  static const control = 36.0;
  static const desktopBreakpoint = 900.0;
  static const listWidth = 400.0;
  static const listWidthMin = 280.0;
  static const listWidthMax = 640.0;
  static const railWidth = 76.0;
}

class AppType {
  /// Windows otherwise starts from Segoe UI and picks a different CJK font for
  /// each character. That mix is what pulls the glyphs apart.
  static final String? uiFont = _windowsCjkFont();

  static String? _windowsCjkFont() {
    if (!Platform.isWindows) return null;
    final locale = Platform.localeName.toLowerCase().replaceAll('-', '_');
    const traditional = ['zh_tw', 'zh_hk', 'zh_mo', 'zh_hant'];
    for (final tag in traditional) {
      if (locale.contains(tag)) return 'Microsoft JhengHei UI';
    }
    return 'Microsoft YaHei UI';
  }

  static const _windowsFallback = [
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'Microsoft JhengHei UI',
    'Microsoft JhengHei',
    'PingFang SC',
    'PingFang TC',
    'PingFang HK',
    'Noto Sans SC',
    'Noto Sans TC',
    'Noto Sans CJK SC',
  ];

  static const _otherFallback = [
    'PingFang SC',
    'Noto Sans SC',
    'Microsoft YaHei UI',
    'Segoe UI',
    'Roboto',
  ];

  static List<String> get fallback => Platform.isWindows ? _windowsFallback : _otherFallback;

  static TextStyle kicker(Color color) => TextStyle(
        color: color,
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.4,
        height: 1.2,
        fontFamily: uiFont,
        fontFamilyFallback: fallback,
      );

  static TextStyle display(Color color) => TextStyle(
        color: color,
        fontSize: AppTokens.display,
        fontWeight: FontWeight.w600,
        height: 1.28,
        letterSpacing: -0.3,
        fontFamily: uiFont,
        fontFamilyFallback: fallback,
      );

  static TextStyle brand(Color color) => TextStyle(
        color: color,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        height: 1.2,
        letterSpacing: 0.2,
        fontFamily: uiFont,
        fontFamilyFallback: fallback,
      );

  static TextStyle section(Color color) => TextStyle(
        color: color,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.3,
        height: 1.2,
        fontFamily: uiFont,
        fontFamilyFallback: fallback,
      );

  static TextStyle listTitle({required Color color, required bool read}) => TextStyle(
        color: color,
        fontSize: 15,
        fontWeight: read ? FontWeight.w400 : FontWeight.w600,
        height: 1.4,
        letterSpacing: -0.05,
        fontFamily: uiFont,
        fontFamilyFallback: fallback,
      );

  static TextStyle dek(Color color) => TextStyle(
        color: color,
        fontSize: 13.5,
        height: 1.55,
        fontFamily: uiFont,
        fontFamilyFallback: fallback,
      );

  static TextStyle readerBody(Color color) => TextStyle(
        color: color,
        fontSize: AppTokens.readerBody,
        height: 1.85,
        letterSpacing: 0,
        fontFamily: uiFont,
        fontFamilyFallback: fallback,
      );

  static TextStyle meta(Color color) => TextStyle(
        color: color,
        fontSize: 11.5,
        height: 1.35,
        letterSpacing: 0.1,
        fontFamily: uiFont,
        fontFamilyFallback: fallback,
      );
}

class AppPalette {
  const AppPalette({
    required this.id,
    required this.isDark,
    required this.bg,
    required this.bgElevated,
    required this.bgMuted,
    required this.fg,
    required this.fgMuted,
    required this.border,
    required this.primary,
    required this.primaryFg,
    required this.accent,
    required this.danger,
    required this.success,
    required this.warning,
    required this.inputBg,
    required this.inputFg,
    required this.placeholder,
    required this.scrollTrack,
    required this.scrollThumb,
    required this.menuBg,
    required this.menuFg,
    required this.menuHover,
  });

  final String id;
  final bool isDark;

  final Color bg;
  final Color bgElevated;
  final Color bgMuted;
  final Color fg;
  final Color fgMuted;
  final Color border;
  final Color primary;
  final Color primaryFg;
  final Color accent;
  final Color danger;
  final Color success;
  final Color warning;
  final Color inputBg;
  final Color inputFg;
  final Color placeholder;
  final Color scrollTrack;
  final Color scrollThumb;
  final Color menuBg;
  final Color menuFg;
  final Color menuHover;

  static const all = [light, sepia, mist, dark, dusk, pine];

  static AppPalette byId(String id) {
    for (final palette in all) {
      if (palette.id == id) return palette;
    }
    return dark;
  }

  static const light = AppPalette(
    id: 'light',
    isDark: false,
    bg: Color(0xFFD8DFCE),
    bgElevated: Color(0xFFE2E8D8),
    bgMuted: Color(0xFFCDD5C3),
    fg: Color(0xFF2F342E),
    fgMuted: Color(0xFF586056),
    border: Color(0xFFC3CBB8),
    primary: Color(0xFF3A5578),
    primaryFg: Color(0xFFE2E8D8),
    accent: Color(0xFFC45A28),
    danger: Color(0xFFB42318),
    success: Color(0xFF3D6B4F),
    warning: Color(0xFF9A6B2F),
    inputBg: Color(0xFFE2E8D8),
    inputFg: Color(0xFF2F342E),
    placeholder: Color(0xFF7A8276),
    scrollTrack: Color(0xFFCDD5C3),
    scrollThumb: Color(0xFFA8B09E),
    menuBg: Color(0xFFE2E8D8),
    menuFg: Color(0xFF2F342E),
    menuHover: Color(0xFFD8DFCE),
  );

  static const sepia = AppPalette(
    id: 'sepia',
    isDark: false,
    bg: Color(0xFFE8D7C3),
    bgElevated: Color(0xFFF3E6D4),
    bgMuted: Color(0xFFDCCBB6),
    fg: Color(0xFF3A2C22),
    fgMuted: Color(0xFF6B5646),
    border: Color(0xFFCDBBA4),
    primary: Color(0xFF8A4B32),
    primaryFg: Color(0xFFF3E6D4),
    accent: Color(0xFFC46A32),
    danger: Color(0xFFA33B32),
    success: Color(0xFF3E6B4A),
    warning: Color(0xFF8A6230),
    inputBg: Color(0xFFF3E6D4),
    inputFg: Color(0xFF3A2C22),
    placeholder: Color(0xFF8A7362),
    scrollTrack: Color(0xFFDCCBB6),
    scrollThumb: Color(0xFFB7A38C),
    menuBg: Color(0xFFF3E6D4),
    menuFg: Color(0xFF3A2C22),
    menuHover: Color(0xFFE8D7C3),
  );

  static const mist = AppPalette(
    id: 'mist',
    isDark: false,
    bg: Color(0xFFE4E2DC),
    bgElevated: Color(0xFFF2F0EA),
    bgMuted: Color(0xFFD8D6CF),
    fg: Color(0xFF2A2C30),
    fgMuted: Color(0xFF5C6168),
    border: Color(0xFFC6C4BC),
    primary: Color(0xFF3D5270),
    primaryFg: Color(0xFFF2F0EA),
    accent: Color(0xFFB85A32),
    danger: Color(0xFFA33B32),
    success: Color(0xFF2F6B52),
    warning: Color(0xFF8A6230),
    inputBg: Color(0xFFF2F0EA),
    inputFg: Color(0xFF2A2C30),
    placeholder: Color(0xFF7A7E84),
    scrollTrack: Color(0xFFD8D6CF),
    scrollThumb: Color(0xFFA8AAA4),
    menuBg: Color(0xFFF2F0EA),
    menuFg: Color(0xFF2A2C30),
    menuHover: Color(0xFFE4E2DC),
  );

  static const dark = AppPalette(
    id: 'dark',
    isDark: true,
    bg: Color(0xFF1A1714),
    bgElevated: Color(0xFF241F1A),
    bgMuted: Color(0xFF312B25),
    fg: Color(0xFFE6DFD4),
    fgMuted: Color(0xFFB3A89A),
    border: Color(0xFF3C352E),
    primary: Color(0xFFC4A574),
    primaryFg: Color(0xFF1A1714),
    accent: Color(0xFFE0A36A),
    danger: Color(0xFFE0A09A),
    success: Color(0xFF8FBF9A),
    warning: Color(0xFFD4B483),
    inputBg: Color(0xFF241F1A),
    inputFg: Color(0xFFE6DFD4),
    placeholder: Color(0xFF8F867A),
    scrollTrack: Color(0xFF241F1A),
    scrollThumb: Color(0xFF4E463E),
    menuBg: Color(0xFF312B25),
    menuFg: Color(0xFFE6DFD4),
    menuHover: Color(0xFF3C352E),
  );

  static const dusk = AppPalette(
    id: 'dusk',
    isDark: true,
    bg: Color(0xFF151922),
    bgElevated: Color(0xFF1E2533),
    bgMuted: Color(0xFF2A3344),
    fg: Color(0xFFE6EAF2),
    fgMuted: Color(0xFFA9B3C5),
    border: Color(0xFF384256),
    primary: Color(0xFF9BB8D4),
    primaryFg: Color(0xFF151922),
    accent: Color(0xFFE0B07A),
    danger: Color(0xFFE0A8A2),
    success: Color(0xFF8FBFAB),
    warning: Color(0xFFD4C08A),
    inputBg: Color(0xFF1E2533),
    inputFg: Color(0xFFE6EAF2),
    placeholder: Color(0xFF8E98AA),
    scrollTrack: Color(0xFF1E2533),
    scrollThumb: Color(0xFF4A566C),
    menuBg: Color(0xFF2A3344),
    menuFg: Color(0xFFE6EAF2),
    menuHover: Color(0xFF384256),
  );

  static const pine = AppPalette(
    id: 'pine',
    isDark: true,
    bg: Color(0xFF141A17),
    bgElevated: Color(0xFF1C2621),
    bgMuted: Color(0xFF2A3830),
    fg: Color(0xFFE4EBE4),
    fgMuted: Color(0xFFA9B8AE),
    border: Color(0xFF3A4A40),
    primary: Color(0xFF9BC4A4),
    primaryFg: Color(0xFF141A17),
    accent: Color(0xFFD4B483),
    danger: Color(0xFFE0A8A2),
    success: Color(0xFF8FBF9A),
    warning: Color(0xFFD4C08A),
    inputBg: Color(0xFF1C2621),
    inputFg: Color(0xFFE4EBE4),
    placeholder: Color(0xFF8A9A90),
    scrollTrack: Color(0xFF1C2621),
    scrollThumb: Color(0xFF4A5C52),
    menuBg: Color(0xFF2A3830),
    menuFg: Color(0xFFE4EBE4),
    menuHover: Color(0xFF3A4A40),
  );
}
