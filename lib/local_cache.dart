import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// ফোনে জমা রাখা ক্যাশ: প্রোফাইল, চ্যাট লিস্ট, মেসেজ। অ্যাপ খুলতেই এগুলো সাথে সাথে দেখায়।
class LocalCache {
  static Directory? _dir;
  static final Map<String, Future<void>> _writing = {};

  static Future<Directory> _d() async {
    final d = _dir ??= Directory('${(await getApplicationSupportDirectory()).path}/mychat_cache');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static String _name(String key) => key.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');

  static Future<dynamic> read(String key) async {
    try {
      final f = File('${(await _d()).path}/${_name(key)}.json');
      if (!await f.exists()) return null;
      return jsonDecode(await f.readAsString());
    } catch (_) {
      return null;
    }
  }

  /// একই key-র লেখা একটার পর একটা হয়, তাই ফাইল নষ্ট হয় না
  static Future<void> write(String key, Object value) {
    final prev = _writing[key] ?? Future.value();
    final next = prev.then((_) async {
      try {
        final d = await _d();
        final tmp = File('${d.path}/${_name(key)}.tmp');
        await tmp.writeAsString(jsonEncode(value), flush: true);
        await tmp.rename('${d.path}/${_name(key)}.json');
      } catch (_) {}
    });
    _writing[key] = next;
    return next;
  }

  /// লগআউটে সব মুছে ফেলো (অন্য অ্যাকাউন্টের ডেটা যেন না দেখায়)
  static Future<void> clearAll() async {
    try {
      final d = await _d();
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
  }
}
