import 'dart:convert';

import 'package:flutter/material.dart' show ThemeMode, ValueNotifier;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'i18n.dart';
import 'themes.dart';

SupabaseClient get _sb => Supabase.instance.client;

/// ব্যাকআপ তোমার নিজের Google Drive-এর লুকানো "app data" ফোল্ডারে একটা JSON ফাইল হিসেবে জমা হয়।
/// (সেটিংস, প্রোফাইল আর তোমার নিজের পাঠানো মেসেজ)
class Backup {
  static const _scope = 'https://www.googleapis.com/auth/drive.appdata';
  static const _name = 'mychat_backup.json';
  static final GoogleSignIn _gs = GoogleSignIn(scopes: [_scope]);

  /// ব্যাকআপ পারমিশন দেওয়া থাকলে true — স্ট্যাটাস ফিচার তখনই খোলে।
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);

  static Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    enabled.value = p.getBool('backup_enabled') == true;
  }

  static Future<void> reset() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('backup_enabled');
    await p.remove('last_backup');
    enabled.value = false;
  }

  /// পারমিশন চাওয়া + প্রথম ব্যাকআপ নেওয়া
  static Future<void> enable() async {
    await backupNow();
  }

  static Future<Map<String, String>> _headers() async {
    var a = await _gs.signInSilently();
    a ??= await _gs.signIn();
    if (a == null) throw 'Google sign-in বাতিল হয়েছে';
    return a.authHeaders;
  }

  static Future<String?> _fileId(Map<String, String> h) async {
    final r = await http.get(
        Uri.parse(
            'https://www.googleapis.com/drive/v3/files?spaces=appDataFolder&fields=files(id,name)&q=name%3D%27$_name%27'),
        headers: h);
    if (r.statusCode != 200) throw 'Drive error ${r.statusCode}: ${r.body}';
    final files = (jsonDecode(r.body)['files'] as List);
    return files.isEmpty ? null : files.first['id'] as String;
  }

  static Future<void> _upload(Map<String, String> h, String data) async {
    final id = await _fileId(h);
    const b = 'mychat_boundary_8f3a';
    final meta = id == null ? {'name': _name, 'parents': ['appDataFolder']} : {'name': _name};
    final body = '--$b\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n${jsonEncode(meta)}\r\n'
        '--$b\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$data\r\n--$b--';
    final url = id == null
        ? 'https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart'
        : 'https://www.googleapis.com/upload/drive/v3/files/$id?uploadType=multipart';
    final hh = {...h, 'Content-Type': 'multipart/related; boundary=$b'};
    final r = id == null
        ? await http.post(Uri.parse(url), headers: hh, body: utf8.encode(body))
        : await http.patch(Uri.parse(url), headers: hh, body: utf8.encode(body));
    if (r.statusCode != 200) throw 'Drive upload failed ${r.statusCode}: ${r.body}';
  }

  static Future<Map<String, dynamic>?> _download(Map<String, String> h) async {
    final id = await _fileId(h);
    if (id == null) return null;
    final r = await http.get(Uri.parse('https://www.googleapis.com/drive/v3/files/$id?alt=media'), headers: h);
    if (r.statusCode != 200) throw 'Drive download failed ${r.statusCode}';
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  static Future<List<Map<String, dynamic>>> _myMessages(String uid) async {
    final out = <Map<String, dynamic>>[];
    for (var from = 0; from < 50000; from += 1000) {
      final rows = await _sb
          .from('messages')
          .select()
          .eq('user_id', uid)
          .order('created_at', ascending: true)
          .range(from, from + 999);
      out.addAll(List<Map<String, dynamic>>.from(rows));
      if (rows.length < 1000) break;
    }
    return out;
  }

  static Future<int> backupNow() async {
    final h = await _headers();
    final u = _sb.auth.currentUser!;
    final p = await SharedPreferences.getInstance();
    final prof = await _sb.from('profiles').select().eq('id', u.id).maybeSingle();
    final msgs = await _myMessages(u.id);
    final data = jsonEncode({
      'version': 3,
      'saved_at': DateTime.now().toUtc().toIso8601String(),
      'email': u.email,
      'settings': {
        'theme': appColor.value,
        'dark': appTheme.value == ThemeMode.dark,
        'lang': appLang.value,
      },
      'profile': prof == null
          ? null
          : {
              'username': prof['username'],
              'avatar_url': prof['avatar_url'],
              'shape': prof['shape'],
              'sound': prof['sound'],
            },
      'messages': msgs,
    });
    await _upload(h, data);
    await p.setInt('last_backup', DateTime.now().millisecondsSinceEpoch);
    await p.setBool('backup_enabled', true);
    enabled.value = true;
    return msgs.length;
  }

  /// সেটিংস + প্রোফাইল ফেরত আনে, আর সার্ভার থেকে মুছে যাওয়া **তোমার নিজের** মেসেজ আবার বসায়।
  static Future<String> restore() async {
    final h = await _headers();
    final d = await _download(h);
    if (d == null) return t('এই Google অ্যাকাউন্টে কোনো ব্যাকআপ পাওয়া যায়নি', 'No backup found in this Google account');
    final u = _sb.auth.currentUser!;
    final s = (d['settings'] ?? {}) as Map;
    if (s['theme'] is int) await setColorTheme(s['theme'] as int);
    if (s['dark'] is bool) await setDark(s['dark'] as bool);
    if (s['lang'] is String) await setLang(s['lang'] as String);

    final prof = d['profile'] as Map?;
    if (prof != null) {
      final upd = <String, dynamic>{};
      for (final k in ['username', 'avatar_url', 'shape', 'sound']) {
        if (prof[k] != null) upd[k] = prof[k];
      }
      if (upd.isNotEmpty) await _sb.from('profiles').update(upd).eq('id', u.id);
    }

    final have = <String>{};
    for (final r in await _myMessages(u.id)) {
      have.add('${DateTime.parse(r['created_at']).millisecondsSinceEpoch}|${r['conversation_id']}|${r['content']}');
    }
    final mine = <Map<String, dynamic>>[];
    for (final raw in (d['messages'] as List? ?? const [])) {
      final m = Map<String, dynamic>.from(raw as Map);
      if (m['user_id'] != u.id) continue;
      final key = '${DateTime.parse(m['created_at']).millisecondsSinceEpoch}|${m['conversation_id']}|${m['content']}';
      if (have.contains(key)) continue;
      m.remove('id');
      mine.add(m);
    }
    var ok = 0;
    for (var i = 0; i < mine.length; i += 100) {
      final part = mine.sublist(i, i + 100 > mine.length ? mine.length : i + 100);
      try {
        await _sb.from('messages').insert(part);
        ok += part.length;
      } catch (_) {
        // কোনো চ্যাট আর না থাকলে/সদস্য না থাকলে সেই মেসেজ বাদ, বাকিগুলো একটা একটা করে চেষ্টা
        for (final row in part) {
          try {
            await _sb.from('messages').insert(row);
            ok++;
          } catch (_) {}
        }
      }
    }
    return t('সেটিংস, প্রোফাইল আর $ok টা মেসেজ ফেরত এসেছে', 'Restored settings, profile and $ok messages');
  }

  /// অ্যাপ চালুর সময়: অটো-ব্যাকআপ চালু থাকলে দিনে একবার নিঃশব্দে ব্যাকআপ নেয়।
  static Future<void> autoIfDue() async {
    try {
      if (_sb.auth.currentUser == null) return;
      final p = await SharedPreferences.getInstance();
      if (p.getBool('auto_backup') == false) return;
      final last = p.getInt('last_backup') ?? 0;
      if (DateTime.now().millisecondsSinceEpoch - last < 86400000) return;
      if (await _gs.signInSilently() == null) return;
      await backupNow();
    } catch (_) {}
  }
}
