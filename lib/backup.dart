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

  /// একই Gmail-এ একাধিক MyChat অ্যাকাউন্ট থাকলে যেন একটা আরেকটার ব্যাকআপ না মোছে
  static String get _myFile => 'mychat_backup_${_sb.auth.currentUser?.id}.json';

  /// interactive=false হলে কখনো Google পপআপ/"Continue" দেখাবে না, না পারলে এরর দেবে
  static Future<Map<String, String>> _headers({bool interactive = true}) async {
    var a = _gs.currentUser ?? await _gs.signInSilently();
    if (a == null) {
      if (!interactive) throw 'Google অ্যাকাউন্ট যুক্ত নেই';
      a = await _gs.signIn();
      if (a != null) await _saveEmail(a.email);
    }
    if (a == null) throw 'Google sign-in বাতিল হয়েছে';
    return a.authHeaders;
  }

  /// একবারই Google অ্যাকাউন্ট বাছাই; পরে সব ব্যাকআপ নিঃশব্দে হবে
  static Future<String> connect() async {
    var a = _gs.currentUser ?? await _gs.signInSilently();
    a ??= await _gs.signIn();
    if (a == null) throw 'Google sign-in বাতিল হয়েছে';
    await _saveEmail(a.email);
    return a.email;
  }

  // ---------- ব্যাকআপ Gmail বাছাই ----------
  /// এই MyChat অ্যাকাউন্টের নির্বাচিত ব্যাকআপ Gmail: আগে ফোন থেকে, না থাকলে অ্যাকাউন্টের তথ্য থেকে
  /// (ফোন বদলালেও যেন একই Gmail আগে থেকে বাছা থাকে)
  static Future<String?> savedEmail() async {
    final p = await SharedPreferences.getInstance();
    final u = _sb.auth.currentUser;
    final k = 'backup_email_${u?.id}';
    final local = p.getString(k);
    if (local != null && local.isNotEmpty) return local;
    final meta = u?.userMetadata?['backup_email'];
    if (meta is String && meta.isNotEmpty) {
      await p.setString(k, meta);
      return meta;
    }
    return null;
  }

  static Future<void> _saveEmail(String e) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('backup_email_${_sb.auth.currentUser?.id}', e);
    try {
      await _sb.auth.updateUser(UserAttributes(data: {'backup_email': e}));
    } catch (_) {}
  }

  /// Gmail বাছাই: Google-এর অ্যাকাউন্ট তালিকা দেখায়। বাছা ইমেইল সেভ হয়।
  static Future<String> chooseAccount() async {
    try {
      await _gs.signOut();
    } catch (_) {}
    final a = await _gs.signIn();
    if (a == null) throw t('Google sign-in বাতিল হয়েছে', 'Google sign-in was cancelled');
    await _saveEmail(a.email);
    return a.email;
  }

  /// সেভ করা Gmail-এই সাইন-ইন আছে কি না দেখো। না থাকলে তালিকা দেখাও; ভুল Gmail বাছলে এরর।
  static Future<void> useSaved(String email) async {
    var a = _gs.currentUser ?? await _gs.signInSilently();
    if (a != null && a.email.toLowerCase() != email.toLowerCase()) {
      await _gs.signOut();
      a = null;
    }
    if (a == null) {
      a = await _gs.signIn();
      if (a == null) throw t('Google sign-in বাতিল হয়েছে', 'Google sign-in was cancelled');
      if (a.email.toLowerCase() != email.toLowerCase()) {
        await _gs.signOut();
        throw t('দয়া করে $email বাছো', 'Please choose $email');
      }
    }
  }

  static Map<String, dynamic>? _cached;

  /// Drive-এ এই অ্যাকাউন্টের ব্যাকআপ আছে কিনা দেখে (ফাইল নামায় না, শুধু তথ্য দেয়)
  static Future<Map<String, dynamic>?> peek() async {
    final h = await _headers();
    final d = await _download(h);
    if (d == null) return null;
    _cached = d;
    int len(String k) => (d[k] as List? ?? const []).length;
    final me = _sb.auth.currentUser!.id;
    return {
      'saved_at': d['saved_at'],
      'messages': (d['messages'] as List? ?? const []).where((m) => (m as Map)['user_id'] == me).length,
      'posts': len('statuses'),
      'chats': len('conversations'),
    };
  }

  static Future<void> markEnabled() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('backup_enabled', true);
    await p.setInt('last_backup', DateTime.now().millisecondsSinceEpoch);
    enabled.value = true;
  }

  static Future<String?> _fileId(Map<String, String> h, [String? name]) async {
    final r = await http.get(
        Uri.parse(
            'https://www.googleapis.com/drive/v3/files?spaces=appDataFolder&fields=files(id,name)&q=name%3D%27${name ?? _myFile}%27'),
        headers: h);
    if (r.statusCode != 200) throw 'Drive error ${r.statusCode}: ${r.body}';
    final files = (jsonDecode(r.body)['files'] as List);
    return files.isEmpty ? null : files.first['id'] as String;
  }

  /// Drive-এর ফাইলের সাইজ/সময় (ডাউনলোড ছাড়াই)
  static Future<Map<String, dynamic>?> _remoteInfo(Map<String, String> h) async {
    for (final n in [_myFile, _name]) {
      final r = await http.get(
          Uri.parse(
              'https://www.googleapis.com/drive/v3/files?spaces=appDataFolder&fields=files(id,name,size,modifiedTime)&q=name%3D%27$n%27'),
          headers: h);
      if (r.statusCode != 200) throw 'Drive error ${r.statusCode}';
      final files = jsonDecode(r.body)['files'] as List;
      if (files.isNotEmpty) {
        return {'bytes': int.tryParse('${files.first['size']}') ?? 0, 'modified': files.first['modifiedTime']};
      }
    }
    return null;
  }

  /// চ্যাট ট্যাবের বারের জন্য: কোনো Google পপআপ ছাড়া ব্যাকআপ আছে কিনা দেখো।
  /// state: found (bytes সহ) | none | signin (Gmail জানা আছে, কিন্তু নীরবে সাইন-ইন হয়নি)
  static Future<Map<String, dynamic>> probe() async {
    final email = await savedEmail();
    if (email == null) return {'state': 'none'};
    try {
      final a = _gs.currentUser ?? await _gs.signInSilently();
      if (a == null || a.email.toLowerCase() != email.toLowerCase()) return {'state': 'signin', 'email': email};
      final info = await _remoteInfo(await a.authHeaders);
      if (info == null) return {'state': 'none', 'email': email};
      return {'state': 'found', 'email': email, ...info};
    } catch (_) {
      return {'state': 'signin', 'email': email};
    }
  }

  static Future<void> _upload(Map<String, String> h, String data) async {
    final id = await _fileId(h);
    const b = 'mychat_boundary_8f3a';
    final meta = id == null ? {'name': _myFile, 'parents': ['appDataFolder']} : {'name': _myFile};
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
    Future<Map<String, dynamic>?> get(String? id) async {
      if (id == null) return null;
      final r = await http.get(Uri.parse('https://www.googleapis.com/drive/v3/files/$id?alt=media'), headers: h);
      if (r.statusCode != 200) throw 'Drive download failed ${r.statusCode}';
      return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    }

    final d = await get(await _fileId(h));
    if (d != null) return d;
    // আগের ভার্সনের ব্যাকআপ (পুরনো নাম): শুধু একই ইমেইলের হলে নেবে
    final old = await get(await _fileId(h, _name));
    return (old != null && old['email'] == _sb.auth.currentUser?.email) ? old : null;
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

  static Future<T> _safe<T>(Future<T> Function() f, T d) async {
    try {
      return await f();
    } catch (_) {
      return d;
    }
  }

  static Future<List<Map<String, dynamic>>> _pageAll(dynamic Function(int from, int to) q, {int max = 50000}) async {
    final out = <Map<String, dynamic>>[];
    for (var from = 0; from < max; from += 1000) {
      final rows = await q(from, from + 999) as List;
      out.addAll(rows.map((e) => Map<String, dynamic>.from(e as Map)));
      if (rows.length < 1000) break;
    }
    return out;
  }

  static Future<List<Map<String, dynamic>>> _byIds(String table, String col, List<String> ids, {String? neqUser}) async {
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < ids.length; i += 100) {
      final c = ids.sublist(i, i + 100 > ids.length ? ids.length : i + 100);
      out.addAll(await _pageAll((a, b) {
        var q = _sb.from(table).select().inFilter(col, c);
        if (neqUser != null) q = q.neq('user_id', neqUser);
        return q.range(a, b);
      }));
    }
    return out;
  }

  static Future<int> _upsertAll(String table, List<Map<String, dynamic>> rows, String conflict) async {
    var ok = 0;
    for (var i = 0; i < rows.length; i += 100) {
      final part = rows.sublist(i, i + 100 > rows.length ? rows.length : i + 100);
      try {
        await _sb.from(table).upsert(part, onConflict: conflict, ignoreDuplicates: true);
        ok += part.length;
      } catch (_) {
        for (final r in part) {
          try {
            await _sb.from(table).upsert(r, onConflict: conflict, ignoreDuplicates: true);
            ok++;
          } catch (_) {}
        }
      }
    }
    return ok;
  }

  static Future<int> backupNow({bool interactive = true}) async {
    final h = await _headers(interactive: interactive);
    final u = _sb.auth.currentUser!;
    final p = await SharedPreferences.getInstance();
    final prof = await _sb.from('profiles').select().eq('id', u.id).maybeSingle();
    final msgs = await _myMessages(u.id);
    // ---- বাকি সব ডেটা (কোনোটা ফেল করলে বাকিগুলো থামবে না) ----
    final convs = await _safe(
        () async => List<Map<String, dynamic>>.from(((await _sb.rpc('my_conversations')) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))),
        <Map<String, dynamic>>[]);
    final cids = [for (final c in convs) c['id'].toString()];
    final themes = <String, dynamic>{};
    for (final c in cids) {
      try {
        themes[c] = await _sb.rpc('get_chat_theme', params: {'cid': c});
      } catch (_) {}
    }
    final others = cids.isEmpty
        ? <Map<String, dynamic>>[]
        : await _safe(() => _byIds('messages', 'conversation_id', cids, neqUser: u.id), <Map<String, dynamic>>[]);
    final gm = await _safe(
        () async => ((await _sb.rpc('get_group_meta')) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList(),
        <Map<String, dynamic>>[]);
    final sts = await _safe(() => _pageAll((a, b) => _sb.from('statuses').select().eq('user_id', u.id).range(a, b)),
        <Map<String, dynamic>>[]);
    final stIds = [for (final x in sts) x['id'].toString()];
    final cms = await _safe(() async {
      final x = await _byIds('status_comments', 'status_id', stIds);
      final y = await _pageAll((a, b) => _sb.from('status_comments').select().eq('user_id', u.id).range(a, b));
      final seen = <String>{};
      return [...x, ...y].where((r) => seen.add(r['id'].toString())).toList();
    }, <Map<String, dynamic>>[]);
    final rxs = await _safe(() async {
      final x = await _byIds('status_reactions', 'status_id', stIds);
      final y = await _pageAll((a, b) => _sb.from('status_reactions').select().eq('user_id', u.id).range(a, b));
      final seen = <String>{};
      return [...x, ...y].where((r) => seen.add('${r['status_id']}|${r['user_id']}')).toList();
    }, <Map<String, dynamic>>[]);
    final reqs = await _safe(() => _pageAll((a, b) => _sb.from('chat_requests').select().range(a, b)),
        <Map<String, dynamic>>[]);
    final pnotifs = await _safe(
        () => _pageAll((a, b) => _sb.from('post_notifs').select().eq('to_user', u.id).range(a, b)),
        <Map<String, dynamic>>[]);
    final data = jsonEncode({
      'version': 4,
      'post_notifs': pnotifs,
      'conversations': convs,
      'chat_themes': themes,
      'group_meta': gm,
      'others_messages': others,
      'statuses': sts,
      'status_comments': cms,
      'status_reactions': rxs,
      'chat_requests': reqs,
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
              'locked': prof['locked'],
              'avatar_public': prof['avatar_public'],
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
    final d = _cached ?? await _download(h);
    _cached = null;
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
      for (final k in ['locked', 'avatar_public']) {
        if (prof[k] != null) {
          try {
            await _sb.from('profiles').update({k: prof[k]}).eq('id', u.id);
          } catch (_) {}
        }
      }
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
    // ---- পোস্ট/স্ট্যাটাস, কমেন্ট, রিঅ্যাকশন (নিজেরগুলো) ----
    List<Map<String, dynamic>> mineOf(String k) => [
          for (final r in (d[k] as List? ?? const []))
            if ((r as Map)['user_id'] == u.id) Map<String, dynamic>.from(r)
        ];
    final posts = await _upsertAll('statuses', mineOf('statuses'), 'id');
    await _upsertAll('status_comments', mineOf('status_comments'), 'id');
    await _upsertAll('status_reactions', mineOf('status_reactions'), 'status_id,user_id');
    await _upsertAll(
        'post_notifs',
        [
          for (final r in (d['post_notifs'] as List? ?? const []))
            if ((r as Map)['to_user'] == u.id) Map<String, dynamic>.from(r)
        ],
        'id');
    // ---- চ্যাট থিম ও গ্রুপের ছবি/আকৃতি (যে চ্যাট এখনো আছে সেগুলোর) ----
    final th = d['chat_themes'];
    if (th is Map) {
      for (final e in th.entries) {
        if (e.value is int) {
          try {
            await _sb.rpc('set_chat_theme', params: {'cid': e.key, 'wp': e.value});
          } catch (_) {}
        }
      }
    }
    for (final g in (d['group_meta'] as List? ?? const [])) {
      final gm = g as Map;
      try {
        await _sb.rpc('set_group_meta', params: {'cid': gm['id'].toString(), 'av': gm['avatar_url'], 'sh': gm['shape']});
      } catch (_) {}
    }
    return t('সেটিংস, প্রোফাইল, $ok টা মেসেজ আর $posts টা পোস্ট ফেরত এসেছে',
        'Restored settings, profile, $ok messages and $posts posts');
  }

  /// অ্যাপ চালুর সময়: অটো-ব্যাকআপ চালু থাকলে দিনে একবার নিঃশব্দে ব্যাকআপ নেয়।
  static Future<void> autoIfDue() async {
    try {
      if (_sb.auth.currentUser == null) return;
      final p = await SharedPreferences.getInstance();
      if (p.getBool('auto_backup') == false) return;
      final last = p.getInt('last_backup') ?? 0;
      if (DateTime.now().millisecondsSinceEpoch - last < 86400000) return;
      if ((_gs.currentUser ?? await _gs.signInSilently()) == null) return;
      await backupNow(interactive: false);
    } catch (_) {}
  }
}
