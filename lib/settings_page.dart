import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'bg_service.dart';
import 'i18n.dart';
import 'main.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _name = TextEditingController(text: myName);
  String _sound = (profiles[myId]?['sound'] as String?) ?? 'default';
  bool _bg = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    bgOnlinePref().then((v) {
      if (mounted) setState(() => _bg = v);
    });
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: m.Text(s)));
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
      _snack(t('প্রোফাইল ছবি বদলানো হয়েছে', 'Profile picture updated'));
    } catch (e) {
      _snack(t('ছবি সেভ হয়নি: $e', 'Picture not saved: $e'));
    }
    if (mounted) setState(() => _busy = false);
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
    await localNotif.show(
      9999,
      t('টেস্ট নোটিফিকেশন', 'Test notification'),
      t('এই সাউন্ডটা বাজবে', 'This sound will play'),
      NotificationDetails(
        android: AndroidNotificationDetails(ch, ch,
            importance: Importance.high, priority: Priority.high),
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
                child: Avatar(myName, uid: myId, radius: 56),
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
            m.Text(t('নোটিফিকেশন সাউন্ড', 'Notification sound'),
                style: Theme.of(context).textTheme.titleMedium),
            for (final e in soundOptions.entries)
              ListTile(
                title: m.Text(tr(e.value.$1)),
                trailing: _sound == e.key
                    ? const Icon(Icons.check_circle, color: Colors.teal)
                    : const Icon(Icons.circle_outlined),
                onTap: () => _setSound(e.key),
              ),
            OutlinedButton.icon(
              onPressed: _test,
              icon: const Icon(Icons.volume_up),
              label: m.Text(t('এই সাউন্ড টেস্ট করো', 'Test this sound')),
            ),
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
