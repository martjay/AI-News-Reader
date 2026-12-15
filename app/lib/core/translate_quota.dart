import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'serial.dart';
import 'translate_providers.dart';

class TranslateMonthUse {
  const TranslateMonthUse({required this.month, this.chars = 0, this.halted = false, this.reason = ''});

  final String month;
  final int chars;
  final bool halted;
  final String reason;

  TranslateMonthUse add(int chars) => TranslateMonthUse(month: month, chars: this.chars + chars, halted: halted, reason: reason);

  Map<String, Object> toJson() => {
        'month': month,
        'chars': chars,
        if (halted) 'halted': true,
        if (reason.isNotEmpty) 'reason': reason,
      };
}

class TranslateLedger {
  TranslateLedger({DateTime Function()? now, Map<String, TranslateMonthUse>? entries})
      : _now = now ?? DateTime.now,
        entries = {...?entries};

  static const storageKey = 'inkbrief.translateUsage';
  static final revision = ValueNotifier<int>(0);
  static final _writes = Serial();
  static Future<TranslateLedger>? _watch;
  static int _watchRevision = -1;

  final DateTime Function() _now;
  final Map<String, TranslateMonthUse> entries;

  String get month {
    final now = _now();
    final m = now.month.toString().padLeft(2, '0');
    return '${now.year}-$m';
  }

  TranslateMonthUse current(String id) {
    final use = entries[id];
    if (use == null || use.month != month) return TranslateMonthUse(month: month);
    return use;
  }

  /// Null when this request may still be sent.
  String? blockReason(TranslateProvider provider, int incoming, {required bool chinese}) {
    final use = current(provider.id);
    if (use.halted) {
      final why = use.reason.trim();
      if (why.isEmpty) return chinese ? '本月已暂停，避免继续计费' : 'Paused this month to avoid further charges';
      return why;
    }
    if (provider.freeChars <= 0) return null;
    if (use.chars + incoming > provider.freeChars) {
      return chinese ? '本月免费额度已用完，已停止调用' : 'Monthly free allowance is used up, so this service was skipped';
    }
    return null;
  }

  void note(String id, int chars) {
    if (chars <= 0) return;
    entries[id] = current(id).add(chars);
  }

  void halt(String id, String reason) {
    final use = current(id);
    entries[id] = TranslateMonthUse(month: use.month, chars: use.chars, halted: true, reason: reason);
  }

  void resume(String id) {
    final use = current(id);
    entries[id] = TranslateMonthUse(month: use.month, chars: use.chars);
  }

  static Future<TranslateLedger> watch() {
    if (_watch != null && _watchRevision == revision.value) return _watch!;
    _watchRevision = revision.value;
    _watch = read();
    return _watch!;
  }

  static Future<TranslateLedger> read() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return TranslateLedger(entries: decodeUsage(prefs.getString(storageKey)));
    } catch (e) {
      if (!'$e'.contains('Binding has not yet been initialized')) {
        debugPrint('translate usage read failed: $e');
      }
      return TranslateLedger();
    }
  }

  static Future<void> persist(TranslateLedger ledger) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        storageKey,
        jsonEncode({for (final entry in ledger.entries.entries) entry.key: entry.value.toJson()}),
      );
      revision.value++;
    } catch (e) {
      if (!'$e'.contains('Binding has not yet been initialized')) {
        debugPrint('translate usage write failed: $e');
      }
    }
  }

  static Future<void> record(String id, int chars) {
    return _writes.run(() async {
      final ledger = await read();
      ledger.note(id, chars);
      await persist(ledger);
    });
  }

  static Future<void> pause(String id, String reason) {
    return _writes.run(() async {
      final ledger = await read();
      ledger.halt(id, reason);
      await persist(ledger);
    });
  }

  static Future<void> clearHalt(String id) {
    return _writes.run(() async {
      final ledger = await read();
      ledger.resume(id);
      await persist(ledger);
    });
  }
}

Map<String, TranslateMonthUse> decodeUsage(String? raw) {
  if (raw == null || raw.isEmpty) return {};
  try {
    final json = jsonDecode(raw);
    if (json is! Map) return {};
    final out = <String, TranslateMonthUse>{};
    for (final entry in json.entries) {
      final value = entry.value;
      if (value is! Map) continue;
      final month = '${value['month'] ?? ''}';
      if (month.isEmpty) continue;
      out['${entry.key}'] = TranslateMonthUse(
        month: month,
        chars: (value['chars'] as num?)?.toInt() ?? 0,
        halted: value['halted'] == true,
        reason: '${value['reason'] ?? ''}',
      );
    }
    return out;
  } catch (_) {
    return {};
  }
}

/// True when the vendor is reporting a balance or quota failure. Rate limits stay out,
/// because those clear on their own and should not pause the service for the month.
bool translationBillingHalt(String kind, String message) {
  final text = message.toLowerCase();
  bool has(String needle) => text.contains(needle);
  return switch (kind) {
    'baidu' => has('54004'),
    'youdao' => RegExp(r'youdao 401\b').hasMatch(text) || has('欠费'),
    'deepl' => has('456') || has('quota exceeded'),
    'tencent' => has('nofreeamount') || has('resourcepackagerunout') || has('serviceisolate') || has('欠费'),
    'aliyun' => has('notenoughbalance') || has('amount.notenough') || has('欠费'),
    'caiyun' => has('quota') || has('余额') || has('额度'),
    'openai' => has('insufficient_quota') || has('exceeded your current quota'),
    _ => false,
  };
}

String formatCharCount(int value) {
  final negative = value < 0;
  final digits = value.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  return negative ? '-$buf' : buf.toString();
}
