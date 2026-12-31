import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Read-only, compact acyclic trie of attested Russian imperative word forms.
/// Lazily opens a bundled asset. No network, huge String set, data rewrite,
/// fuzzy spelling or intent prediction.
final class KeeperRuImperatives {
  static const asset = 'assets/linguistics/ru_imperatives.qvi';
  static Future<ByteData?>? _cached;
  static Future<ByteData?> _load() async {
    try {
      final blob = await rootBundle.load(asset);
      return blob.lengthInBytes <= 4 * 1024 * 1024 ? blob : null;
    } catch (_) {
      // Optional dictionary missing/corrupt: keep original strict path.
      return null;
    }
  }

  static Future<bool> contains(String word) async {
    final blob = await (_cached ??= _load());
    return blob != null && lookup(blob, word);
  }

  static bool lookup(ByteData b, String word) {
    if (word.length < 2 ||
        word.length > 40 ||
        b.lengthInBytes < 20 ||
        b.getUint32(0, Endian.big) != 0x51564931) {
      return false;
    }
    final n = b.getUint32(4, Endian.little);
    var state = b.getUint32(8, Endian.little);
    final edgeBase = 12 + (n + 1) * 4;
    if (n == 0 ||
        state >= n ||
        edgeBase > b.lengthInBytes ||
        (b.lengthInBytes - edgeBase) % 4 != 0) {
      return false;
    }
    final edgeCount = (b.lengthInBytes - edgeBase) ~/ 4;
    int offset(int s) => b.getUint32(12 + s * 4, Endian.little);
    for (final ch in word.codeUnits) {
      final letter = ch == 0x451 ? 32 : ch - 0x430;
      if (letter < 0 || letter > 32 || (letter == 32 && ch != 0x451)) {
        return false;
      }
      final lo = offset(state) & 0x7fffffff;
      final hi = offset(state + 1) & 0x7fffffff;
      if (lo > hi || hi > edgeCount || hi - lo > 33) return false;
      var next = -1;
      for (var i = lo; i < hi; i++) {
        final e = b.getUint32(edgeBase + i * 4, Endian.little);
        if (e >>> 24 == letter) {
          next = e & 0xffffff;
          break;
        }
        if (e >>> 24 > letter) break;
      }
      if (next < 0 || next >= state) return false;
      state = next;
    }
    return offset(state) & 0x80000000 != 0;
  }
}
