import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'bg_service.dart';
import 'i18n.dart';
import 'main.dart';
import 'settings_page.dart';
import 'themes.dart';
import 'widgets.dart';

export 'status_tab.dart';

// ---------------- সাধারণ UI সাহায্যকারী ----------------
Color cardBg(BuildContext c) =>
    Theme.of(c).brightness == Brightness.dark ? const Color(0xFF1A2623) : Colors.white;

Color softPrimary(BuildContext c) => Theme.of(c).colorScheme.primary.withAlpha(
    Theme.of(c).brightness == Brightness.dark ? 50 : 28);

const wallpapers = <(String, Color, Color)>[
  ('Default', Color(0xFFFFFFFF), Color(0xFF0E0F1A)),
  ('Mint', Color(0xFFE3F4EF), Color(0xFF12201D)),
  ('Sky', Color(0xFFE6F0FA), Color(0xFF111B26)),
  ('Sand', Color(0xFFF6EFE2), Color(0xFF241F16)),
  ('Rose', Color(0xFFFAEAEE), Color(0xFF261519)),
  ('Lavender', Color(0xFFEEE9F8), Color(0xFF1B1726)),
  ('Slate', Color(0xFFE8EBEE), Color(0xFF171A1D)),
  ('White', Color(0xFFFFFFFF), Color(0xFF000000)),
];

final wallpaperIdx = ValueNotifier<int>(0);
final privRead = ValueNotifier<bool>(true);
final privSeen = ValueNotifier<bool>(true);

Future<void> loadUiPrefs() async {
  final p = await SharedPreferences.getInstance();
  wallpaperIdx.value = (p.getInt('wallpaper') ?? 0).clamp(0, wallpapers.length - 1);
  privRead.value = p.getBool('priv_read') ?? true;
  privSeen.value = p.getBool('priv_seen') ?? true;
}

Widget _sectionCard(BuildContext context, List<Widget> rows) => Container(
      decoration: BoxDecoration(color: cardBg(context), borderRadius: BorderRadius.circular(20)),
      child: Column(children: rows),
    );

Widget _row(BuildContext context, IconData icon, String title,
    {String? trailing, VoidCallback? onTap, Color? color}) {
  return ListTile(
    leading: Icon(icon, color: color),
    title: m.Text(title, style: TextStyle(fontSize: 16, color: color)),
    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
      if (trailing != null)
        m.Text(trailing, style: TextStyle(color: Theme.of(context).hintColor)),
      const Icon(Icons.chevron_right),
    ]),
    onTap: onTap,
  );
}

void _go(BuildContext c, Widget page) =>
    Navigator.push(c, MaterialPageRoute(builder: (_) => page));

// ---------------- সেটিংস (ছবির ডিজাইন অনুযায়ী) ----------------
class SettingsHub extends StatefulWidget {
  const SettingsHub({super.key});

  @override
  State<SettingsHub> createState() => _SettingsHubState();
}

class _SettingsHubState extends State<SettingsHub> {
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: appLang,
      builder: (context, lang, _) => ValueListenableBuilder<int>(
        valueListenable: appColor,
        builder: (context, __, ___) {
          final status = (profiles[myId]?['status'] as String?) ?? '';
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: m.Text(t('সেটিংস', 'Settings'),
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage()));
                  if (mounted) setState(() {});
                },
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: cardBg(context), borderRadius: BorderRadius.circular(20)),
                  child: Row(children: [
                    Avatar(myName, uid: myId, radius: 36, online: true, profile: false),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        m.Text(myName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        m.Text(status.isEmpty ? 'Hey there! 👋' : status,
                            style: TextStyle(color: Theme.of(context).hintColor)),
                      ]),
                    ),
                    const Icon(Icons.chevron_right),
                  ]),
                ),
              ),
              const SizedBox(height: 16),
              _sectionCard(context, [
                _row(context, Icons.person, t('অ্যাকাউন্ট', 'Account'), onTap: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage()));
                  if (mounted) setState(() {});
                }),
                _row(context, Icons.dark_mode, t('অ্যাপিয়ারেন্স', 'Appearance'),
                    trailing: curColor.name, onTap: () => _go(context, const AppearancePage())),
                _row(context, Icons.notifications, t('নোটিফিকেশন', 'Notifications'),
                    onTap: () => _go(context, const NotificationsPage())),
                _row(context, Icons.lock, t('প্রাইভেসি', 'Privacy'),
                    onTap: () => _go(context, const PrivacyPage())),
                _row(context, Icons.palette, t('চ্যাট ওয়ালপেপার', 'Chat Wallpaper'),
                    onTap: () => _go(context, const WallpaperPage())),
                _row(context, Icons.language, t('ভাষা', 'Language'),
                    trailing: lang == 'en' ? 'English' : 'বাংলা', onTap: () => _pickLanguage(context)),
              ]),
              const SizedBox(height: 16),
              _sectionCard(context, [
                _row(context, Icons.info, t('MyChat সম্পর্কে', 'About MyChat'), onTap: () {
                  showAboutDialog(
                    context: context,
                    applicationName: 'MyChat',
                    applicationVersion: '1.0',
                    children: [
                      m.Text(t('একটি সহজ ও পরিচ্ছন্ন চ্যাট অ্যাপ।', 'A simple, clean chat app.')),
                      const SizedBox(height: 12),
                      m.Text(t('ডেভেলপারের যোগাযোগ', 'Developer contact'),
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      TextButton.icon(
                        onPressed: () => launchUrl(Uri.parse('mailto:rajonayed@gmail.com')),
                        icon: const Icon(Icons.email_outlined),
                        label: const m.Text('rajonayed@gmail.com'),
                      ),
                    ],
                  );
                }),
                _row(context, Icons.help_outline, t('সাহায্য ও সহায়তা', 'Help & Support'),
                    onTap: () => _go(context, const HelpPage())),
              ]),
              const SizedBox(height: 20),
              SizedBox(
                height: 52,
                child: FilledButton.tonalIcon(
                  onPressed: () => doLogout(),
                  icon: const Icon(Icons.logout),
                  label: m.Text(t('লগআউট', 'Logout')),
                ),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => confirmDeleteAccount(context),
                icon: const Icon(Icons.delete_forever, color: Colors.red),
                label: m.Text(t('অ্যাকাউন্ট ডিলিট', 'Delete account'), style: const TextStyle(color: Colors.red)),
              ),
            ],
          );
        },
      ),
    );
  }

  void _pickLanguage(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: const m.Text('English'),
            trailing: isEn ? const Icon(Icons.check) : null,
            onTap: () {
              setLang('en');
              Navigator.pop(context);
            },
          ),
          ListTile(
            title: const m.Text('বাংলা'),
            trailing: !isEn ? const Icon(Icons.check) : null,
            onTap: () {
              setLang('bn');
              Navigator.pop(context);
            },
          ),
        ]),
      ),
    );
  }
}

class _SubPage extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _SubPage({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: appLang,
      builder: (context, _, __) => Scaffold(
        appBar: AppBar(title: m.Text(title)),
        body: ListView(padding: const EdgeInsets.all(16), children: children),
      ),
    );
  }
}

class AppearancePage extends StatelessWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: appColor,
      builder: (context, sel, _) => _SubPage(
        title: t('অ্যাপিয়ারেন্স', 'Appearance'),
        children: [
          _sectionCard(context, [
            ValueListenableBuilder<ThemeMode>(
              valueListenable: appTheme,
              builder: (context, mode, _) => SwitchListTile(
                secondary: const Icon(Icons.dark_mode),
                title: m.Text(t('ডার্ক মোড', 'Dark mode')),
                value: mode == ThemeMode.dark,
                onChanged: (v) => setDark(v),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          m.Text(t('থিমের রং', 'Theme colour'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(spacing: 12, runSpacing: 12, children: [
            for (var i = 0; i < colorThemes.length; i++)
              GestureDetector(
                onTap: () => setColorTheme(i),
                child: Column(children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: colorThemes[i].c1,
                    child: i == sel ? const Icon(Icons.check, color: Colors.white) : null,
                  ),
                  const SizedBox(height: 4),
                  m.Text(colorThemes[i].name, style: const TextStyle(fontSize: 12)),
                ]),
              ),
          ]),
        ],
      ),
    );
  }
}

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  String _sound = (profiles[myId]?['sound'] as String?) ?? 'mychat';
  bool _bg = false;

  @override
  void initState() {
    super.initState();
    bgOnlinePref().then((v) {
      if (mounted) setState(() => _bg = v);
    });
  }

  Future<void> _set(String key) async {
    setState(() => _sound = key);
    try {
      await supabase.from('profiles').update({'sound': key}).eq('id', myId);
      profiles[myId]?['sound'] = key;
    } catch (_) {}
    final ch = 'msg_$key';
    if (kIsWeb) return;
    await localNotif.show(
      9999,
      t('টেস্ট নোটিফিকেশন', 'Test notification'),
      t('এই সাউন্ডটা বাজবে', 'This sound will play'),
      NotificationDetails(
        android: AndroidNotificationDetails(ch, ch, importance: Importance.max, priority: Priority.high),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _SubPage(
      title: t('নোটিফিকেশন', 'Notifications'),
      children: [
        _sectionCard(context, [
          SwitchListTile(
            secondary: const Icon(Icons.wifi),
            title: m.Text(t('অ্যাপ বন্ধ থাকলেও অনলাইন দেখাও', 'Stay online when app is closed')),
            value: _bg,
            onChanged: (v) async {
              setState(() => _bg = v);
              await setBgOnline(v);
            },
          ),
        ]),
        const SizedBox(height: 16),
        m.Text(t('নোটিফিকেশন সাউন্ড', 'Notification sound'), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        _sectionCard(context, [
          for (final e in soundOptions.entries)
            ListTile(
              title: m.Text(tr(e.value.$1)),
              trailing: _sound == e.key
                  ? Icon(Icons.check_circle, color: Theme.of(context).colorScheme.primary)
                  : const Icon(Icons.circle_outlined),
              onTap: () => _set(e.key),
            ),
        ]),
      ],
    );
  }
}

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  Future<void> _save(String k, bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(k, v);
  }

  @override
  Widget build(BuildContext context) {
    return _SubPage(
      title: t('প্রাইভেসি', 'Privacy'),
      children: [
        _sectionCard(context, [
          StatefulBuilder(
            builder: (context, set) => SwitchListTile(
              secondary: const Icon(Icons.lock_outline),
              title: m.Text(t('আমার প্রোফাইল লক করো', 'Lock my profile')),
              subtitle: m.Text(t('লক থাকলে কানেক্ট না থাকা কেউ তোমার পোস্ট/স্ট্যাটাস প্রোফাইলে দেখতে পারবে না',
                  'When locked, people not connected with you cannot see your posts on your profile')),
              value: profiles[myId]?['locked'] == true,
              onChanged: (x) async {
                profiles[myId] = {...?profiles[myId], 'locked': x};
                set(() {});
                try {
                  await supabase.from('profiles').update({'locked': x}).eq('id', myId);
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: m.Text('$e')));
                  }
                }
              },
            ),
          ),
          StatefulBuilder(
            builder: (context, set) => SwitchListTile(
              secondary: const Icon(Icons.photo_camera_back_outlined),
              title: m.Text(t('প্রোফাইল ছবি সেভ করতে দাও', 'Allow saving my profile photo')),
              subtitle: m.Text(t('বন্ধ থাকলে অন্যরা ছবি বড় করে দেখতে পারবে, কিন্তু সেভ করতে পারবে না',
                  'If off, others can view your photo but cannot save it')),
              value: profiles[myId]?['avatar_public'] == true,
              onChanged: (x) async {
                profiles[myId] = {...?profiles[myId], 'avatar_public': x};
                set(() {});
                try {
                  await supabase.from('profiles').update({'avatar_public': x}).eq('id', myId);
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: m.Text('$e')));
                  }
                }
              },
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: privRead,
            builder: (context, v, _) => SwitchListTile(
              secondary: const Icon(Icons.done_all),
              title: m.Text(t('রিড রিসিপ্ট', 'Read receipts')),
              subtitle: m.Text(t('বন্ধ করলে অন্যরা জানবে না তুমি মেসেজ পড়েছ কি না',
                  "If off, others won't see when you read their messages")),
              value: v,
              onChanged: (x) {
                privRead.value = x;
                _save('priv_read', x);
              },
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: privSeen,
            builder: (context, v, _) => SwitchListTile(
              secondary: const Icon(Icons.visibility),
              title: m.Text(t('শেষ দেখা', 'Last seen')),
              subtitle: m.Text(t('বন্ধ করলে তোমার "শেষ দেখা" আর আপডেট হবে না',
                  'If off, your "last seen" stops updating')),
              value: v,
              onChanged: (x) {
                privSeen.value = x;
                _save('priv_seen', x);
              },
            ),
          ),
        ]),
      ],
    );
  }
}

class WallpaperPage extends StatelessWidget {
  const WallpaperPage({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<int>(
      valueListenable: wallpaperIdx,
      builder: (context, sel, _) => _SubPage(
        title: t('চ্যাট ওয়ালপেপার', 'Chat Wallpaper'),
        children: [
          Wrap(spacing: 14, runSpacing: 14, children: [
            for (var i = 0; i < wallpapers.length; i++)
              GestureDetector(
                onTap: () async {
                  wallpaperIdx.value = i;
                  final p = await SharedPreferences.getInstance();
                  await p.setInt('wallpaper', i);
                },
                child: Column(children: [
                  Container(
                    width: 86,
                    height: 110,
                    decoration: BoxDecoration(
                      color: dark ? wallpapers[i].$3 : wallpapers[i].$2,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color: i == sel ? Theme.of(context).colorScheme.primary : Colors.black12,
                          width: i == sel ? 3 : 1),
                    ),
                    child: Align(
                      alignment: Alignment.bottomRight,
                      child: Container(
                        margin: const EdgeInsets.all(8),
                        width: 44,
                        height: 16,
                        decoration: BoxDecoration(
                            color: softPrimary(context).withAlpha(120), borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  m.Text(wallpapers[i].$1, style: const TextStyle(fontSize: 12)),
                ]),
              ),
          ]),
        ],
      ),
    );
  }
}

class HelpPage extends StatelessWidget {
  const HelpPage({super.key});

  @override
  Widget build(BuildContext context) {
    return _SubPage(
      title: t('সাহায্য ও সহায়তা', 'Help & Support'),
      children: [
        _sectionCard(context, [
          ListTile(
            leading: const Icon(Icons.search),
            title: m.Text(t('কীভাবে চ্যাট শুরু করব?', 'How do I start a chat?')),
            subtitle: m.Text(t('সার্চ আইকন বা নিচের পেন্সিল বাটনে হুবহু ইউজারনেম লিখে খোঁজো।',
                'Use the search icon or the pencil button and type the exact username.')),
          ),
          ListTile(
            leading: const Icon(Icons.cloud_upload),
            title: m.Text(t('ব্যাকআপ কোথায়?', 'Where is backup?')),
            subtitle: m.Text(t('সেটিংস → অ্যাকাউন্ট → ব্যাকআপ (Google Drive)।',
                'Settings → Account → Backup (Google Drive).')),
          ),
          ListTile(
            leading: const Icon(Icons.volume_up),
            title: m.Text(t('নোটিফিকেশন সাউন্ড বদলাব কীভাবে?', 'How do I change the sound?')),
            subtitle: m.Text(t('সেটিংস → নোটিফিকেশন থেকে সাউন্ড বেছে নাও।',
                'Settings → Notifications and pick a sound.')),
          ),
        ]),
      ],
    );
  }
}

// ---------------- শেয়ারড চ্যাট থিম (দুজনেরই বদলায়) ----------------
class ChatThemePage extends StatefulWidget {
  final String conversationId;
  final int current;
  final void Function(int) onPicked;
  const ChatThemePage({super.key, required this.conversationId, required this.current, required this.onPicked});

  @override
  State<ChatThemePage> createState() => _ChatThemePageState();
}

class _ChatThemePageState extends State<ChatThemePage> {
  late int _sel = widget.current;

  Future<void> _pick(int i) async {
    try {
      await supabase.rpc('set_chat_theme', params: {'cid': widget.conversationId, 'wp': i});
      setState(() => _sel = i);
      widget.onPicked(i);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: m.Text(t('থিম বদলানো যায়নি: $e', 'Could not change theme: $e'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return _SubPage(
      title: t('চ্যাট থিম', 'Chat Theme'),
      children: [
        m.Text(t('এই থিম এই চ্যাটের দুজনের কাছেই বদলে যাবে।', 'This theme changes for everyone in this chat.'),
            style: TextStyle(color: Theme.of(context).hintColor)),
        const SizedBox(height: 14),
        Wrap(spacing: 14, runSpacing: 14, children: [
          for (var i = 0; i < wallpapers.length; i++)
            GestureDetector(
              onTap: () => _pick(i),
              child: Column(children: [
                Container(
                  width: 86,
                  height: 110,
                  decoration: BoxDecoration(
                    color: dark ? wallpapers[i].$3 : wallpapers[i].$2,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: i == _sel ? Theme.of(context).colorScheme.primary : Colors.black12,
                        width: i == _sel ? 3 : 1),
                  ),
                ),
                const SizedBox(height: 4),
                m.Text(wallpapers[i].$1, style: const TextStyle(fontSize: 12)),
              ]),
            ),
        ]),
      ],
    );
  }
}
