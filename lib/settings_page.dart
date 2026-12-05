import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'backup.dart';
import 'bg_service.dart';
import 'i18n.dart';
import 'main.dart';
import 'shapes.dart';
import 'themes.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _name = TextEditingController(text: myName);
  String _sound = (profiles[myId]?['sound'] as String?) ?? 'mychat';
  bool _bg = false;
  bool _busy = false;
  bool _auto = true;
  bool _bkBusy = false;
  int? _last;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() {
        _auto = p.getBool('auto_backup') ?? true;
        _last = p.getInt('last_backup');
      });
    });
    bgOnlinePref().then((v) {
      if (mounted) setState(() => _bg = v);
    });
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: m.Text(s)));
  }

  Future<void> _setShape(int i) async {
    try {
      await supabase.from('profiles').update({'shape': i}).eq('id', myId);
      profiles[myId]?['shape'] = i;
      if (mounted) setState(() {});
    } catch (e) {
      _snack(t('সেভ হয়নি: $e', 'Not saved: $e'));
    }
  }

  Future<void> _bkRun(Future<String> Function() f) async {
    setState(() => _bkBusy = true);
    try {
      _snack(await f());
    } catch (e) {
      _snack('$e');
    }
    final p = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _bkBusy = false;
        _last = p.getInt('last_backup');
      });
    }
  }

  Future<void> _saveName() async {
    final n = _name.text.trim();
    if (n.isEmpty) return;
    try {
      await supabase.from('profiles').update({'username': n}).eq('id', myId);
      profiles[myId]?['username'] = n;
      _snack(t('নাম বদলানো হয়েছে', 'Name updated'));
    } catch (e) {
      _snack(t('সেভ হয়নি: $e', 'Not saved: $e'));
    }
  }

  Future<void> _pickAvatar() async {
    try {
      final res = await FilePicker.platform
          .pickFiles(type: FileType.image, withData: true);
      if (res == null || res.files.isEmpty) return;
      final f = res.files.first;
      final bytes = f.bytes;
      if (bytes == null) return;
      if (bytes.length > 8 * 1024 * 1024) {
        _snack(t('ছবি ৮ MB-এর বেশি হতে পারবে না', 'Image must be under 8 MB'));
        return;
      }
      setState(() => _busy = true);
      var ext = (f.extension ?? 'jpg').toLowerCase();
      if (!RegExp(r'^[a-z0-9]{1,5}$').hasMatch(ext)) ext = 'jpg';
      final path = '$myId/avatar_${DateTime.now().millisecondsSinceEpoch}.$ext';
      await supabase.storage.from('avatars').uploadBinary(path, bytes,
          fileOptions: FileOptions(contentType: mimeOf(ext)));
      final url = supabase.storage.from('avatars').getPublicUrl(path);
      await supabase.from('profiles').update({'avatar_url': url}).eq('id', myId);
      profiles[myId]?['avatar_url'] = url;
      final cap = await _askCaption();
      if (cap != null) {
        try {
          await supabase.from('statuses').insert({'user_id': myId, 'text': cap, 'image_url': url});
        } catch (_) {}
      }
      _snack(t('প্রোফাইল ছবি বদলানো হয়েছে', 'Profile picture updated'));
    } catch (e) {
      _snack(t('ছবি সেভ হয়নি: $e', 'Picture not saved: $e'));
    }
    if (mounted) setState(() => _busy = false);
  }

  /// ক্যাপশনসহ স্ট্যাটাসে পোস্ট করতে চাইলে লেখা ফেরত দেয়, না চাইলে null
  Future<String?> _askCaption() {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: m.Text(t('প্রোফাইল ছবি', 'Profile picture')),
        content: TextField(
          controller: c,
          maxLines: 3,
          minLines: 1,
          decoration: InputDecoration(hintText: t('ক্যাপশন লেখো (ঐচ্ছিক)...', 'Write a caption (optional)...')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: m.Text(t('শুধু ছবি বদলাও', 'Only change photo'))),
          FilledButton(
              onPressed: () => Navigator.pop(d, c.text.trim()), child: m.Text(t('স্ট্যাটাসেও পোস্ট করো', 'Also post to status'))),
        ],
      ),
    );
  }

  Future<void> _setSound(String key) async {
    setState(() => _sound = key);
    try {
      await supabase.from('profiles').update({'sound': key}).eq('id', myId);
      profiles[myId]?['sound'] = key;
    } catch (e) {
      _snack(t('সেভ হয়নি: $e', 'Not saved: $e'));
    }
  }

  Future<void> _test() async {
    final ch = 'msg_$_sound';
    if (kIsWeb) return;
    await localNotif.show(
      9999,
      t('টেস্ট নোটিফিকেশন', 'Test notification'),
      t('এই সাউন্ডটা বাজবে', 'This sound will play'),
      NotificationDetails(
        android: AndroidNotificationDetails(ch, ch,
            importance: Importance.max, priority: Priority.high),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: appLang,
      builder: (context, lang, _) => Scaffold(
        appBar: AppBar(title: m.Text(t('সেটিংস', 'Settings'))),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: GestureDetector(
                onTap: _busy ? null : _pickAvatar,
                child: Avatar(myName, uid: myId, radius: 56, profile: false),
              ),
            ),
            Center(
              child: TextButton.icon(
                onPressed: _busy ? null : _pickAvatar,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.photo_camera),
                label: m.Text(t('প্রোফাইল ছবি বদলাও', 'Change profile picture')),
              ),
            ),
            const SizedBox(height: 8),
            m.Text(t('প্রোফাইল ছবির আকৃতি', 'Photo shape'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Builder(builder: (context) {
              final sv = profiles[myId]?['shape'];
              final cur = sv is int ? sv : 5;
              final img = profiles[myId]?['avatar_url'] as String?;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < shapes.length; i++)
                    GestureDetector(
                      onTap: () => _setShape(i),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          border: Border.all(
                              color: cur == i ? curColor.c1 : Colors.transparent, width: 2.5),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(children: [
                          ShapeAvatar(url: img, name: myName, shape: i, size: 56),
                          m.Text(shapes[i].name, style: const TextStyle(fontSize: 10)),
                        ]),
                      ),
                    ),
                ],
              );
            }),
            const SizedBox(height: 16),
            m.Text(t('আমার নাম', 'My name'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _name,
                  decoration: const InputDecoration(border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: _saveName, child: m.Text(t('সেভ', 'Save'))),
            ]),
            const Divider(height: 32),
            ValueListenableBuilder<ThemeMode>(
              valueListenable: appTheme,
              builder: (context, mode, _) => SwitchListTile(
                secondary: const Icon(Icons.dark_mode),
                title: m.Text(t('ডার্ক মোড', 'Dark mode')),
                value: mode == ThemeMode.dark,
                onChanged: (v) => setDark(v),
              ),
            ),
            ValueListenableBuilder<int>(
              valueListenable: appColor,
              builder: (context, cur, _) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: m.Text(t('থিমের রং', 'Theme colour'),
                        style: Theme.of(context).textTheme.titleMedium),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(spacing: 12, runSpacing: 8, children: [
                      for (var i = 0; i < colorThemes.length; i++)
                        GestureDetector(
                          onTap: () => setColorTheme(i),
                          child: Column(children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                gradient: colorThemes[i].grad,
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: cur == i ? Colors.black87 : Colors.transparent,
                                    width: 3),
                              ),
                              child: cur == i
                                  ? const Icon(Icons.check, color: Colors.white)
                                  : null,
                            ),
                            m.Text(colorThemes[i].name, style: const TextStyle(fontSize: 10)),
                          ]),
                        ),
                    ]),
                  ),
                ]),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.language),
              title: m.Text(t('ভাষা', 'Language')),
              trailing: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'bn', label: m.Text('বাংলা')),
                  ButtonSegment(value: 'en', label: m.Text('English')),
                ],
                selected: {lang},
                onSelectionChanged: (s) => setLang(s.first),
              ),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.wifi),
              title: m.Text(t('অ্যাপ বন্ধ থাকলেও অনলাইন দেখাও', 'Stay online when app is closed')),
              subtitle: m.Text(t(
                  'ইন্টারনেট থাকলে অন্যরা তোমাকে অনলাইন দেখবে। এজন্য একটা স্থায়ী নোটিফিকেশন থাকবে।',
                  'Others see you online while you have internet. A persistent notification is shown.')),
              value: _bg,
              onChanged: (v) async {
                setState(() => _bg = v);
                await setBgOnline(v);
              },
            ),
            const Divider(height: 32),
            m.Text(t('ব্যাকআপ (Google Drive)', 'Backup (Google Drive)'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            m.Text(
              t('সেটিংস, প্রোফাইল আর তোমার নিজের মেসেজ তোমার Google Drive-এর লুকানো ফোল্ডারে জমা থাকবে।',
                  'Settings, profile and your own messages are saved to a hidden folder in your Google Drive.'),
              style: const TextStyle(fontSize: 12),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _auto,
              title: m.Text(t('প্রতিদিন অটো ব্যাকআপ', 'Daily auto backup')),
              onChanged: (v) async {
                final p = await SharedPreferences.getInstance();
                await p.setBool('auto_backup', v);
                setState(() => _auto = v);
              },
            ),
            m.Text(
              '${t('শেষ ব্যাকআপ', 'Last backup')}: ${_last == null ? t('এখনো না', 'never') : DateTime.fromMillisecondsSinceEpoch(_last!).toString().substring(0, 16)}',
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _bkBusy
                      ? null
                      : () => _bkRun(() async {
                            final n = await Backup.backupNow();
                            return t('ব্যাকআপ হয়েছে ($n টা মেসেজ)', 'Backup saved ($n messages)');
                          }),
                  icon: _bkBusy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.cloud_upload),
                  label: m.Text(t('এখনই ব্যাকআপ', 'Backup now')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _bkBusy ? null : () => _bkRun(Backup.restore),
                  icon: const Icon(Icons.cloud_download),
                  label: m.Text(t('ফেরত আনো', 'Restore')),
                ),
              ),
            ]),
            const SizedBox(height: 24),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.red),
              title: m.Text(t('লগআউট', 'Log out')),
              onTap: () async {
                Navigator.pop(context);
                await doLogout();
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever, color: Colors.red),
              title: m.Text(t('অ্যাকাউন্ট ডিলিট', 'Delete account'), style: const TextStyle(color: Colors.red)),
              onTap: () => confirmDeleteAccount(context),
            ),
          ],
        ),
      ),
    );
  }
}

String mimeOf(String ext) {
  switch (ext.toLowerCase()) {
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'png':
      return 'image/png';
    case 'gif':
      return 'image/gif';
    case 'webp':
      return 'image/webp';
    case 'm4a':
      return 'audio/mp4';
    case 'mp3':
      return 'audio/mpeg';
    case 'mp4':
      return 'video/mp4';
    case 'pdf':
      return 'application/pdf';
    default:
      return 'application/octet-stream';
  }
}
