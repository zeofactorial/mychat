import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io' show File;

/// ভয়েস রেকর্ডের ফাইল পাথ (ওয়েবে ফাইল সিস্টেম নেই)
Future<String> recPath(String prefix) async {
  if (kIsWeb) return '$prefix.wav';
  final dir = await getTemporaryDirectory();
  return '${dir.path}/${prefix}_${DateTime.now().millisecondsSinceEpoch}.m4a';
}

RecordConfig recConfig() => kIsWeb
    ? const RecordConfig(encoder: AudioEncoder.wav)
    : const RecordConfig(encoder: AudioEncoder.aacLc);

String get recExt => kIsWeb ? 'wav' : 'm4a';

/// রেকর্ড করা ফাইলের বাইট (ওয়েবে path = blob URL)
Future<Uint8List> recBytes(String path) async {
  if (kIsWeb) return (await http.get(Uri.parse(path))).bodyBytes;
  return File(path).readAsBytes();
}
