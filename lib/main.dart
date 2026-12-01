import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  await initFcm();
  runApp(const MyChatApp());
}

final supabase = Supabase.instance.client;

// ---------------- গ্লোবাল স্টেট ----------------
bool fcmReady = false;
final localNotif = FlutterLocalNotificationsPlugin();
final onlineUsers = ValueNotifier<Set<String>>(<String>{});
Map<String, Map<String, dynamic>> profiles = {};
String? openConversationId; // যে চ্যাট এখন খোলা আছে
String get myId => supabase.auth.currentUser!.id;

// নোটিফিকেশন সাউন্ডের তালিকা: key -> (নাম, সাউন্ডের URI)
const Map<String, (String, String?)> soundOptions = {
  'default': ('ডিফল্ট নোটিফিকেশন', 'content://settings/system/notification_sound'),
  'ringtone': ('রিংটোন', 'content://settings/system/ringtone'),
  'alarm': ('অ্যালার্ম', 'content://settings/system/alarm_alert'),
  'silent': ('নিঃশব্দ', null),
};

Future<void> initFcm() async {
  try {
    await Firebase.initializeApp();
    await localNotif.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ));
    final android = localNotif.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    for (final e in soundOptions.entries) {
      final uri = e.value.$2;
      await android?.createNotificationChannel(AndroidNotificationChannel(
        'msg_${e.key}',
        e.value.$1,
        importance: Importance.high,
        playSound: uri != null,
        sound: uri == null ? null : UriAndroidNotificationSound(uri),
      ));
    }
    // অ্যাপ খোলা থাকলে নোটিফিকেশন নিজে দেখাতে হয়
    FirebaseMessaging.onMessage.listen((msg) {
      final n = msg.notification;
      if (n == null) return;
      if (msg.data['conversation_id'] == openConversationId) return;
      final ch = msg.data['channel'] ?? 'msg_default';
      localNotif.show(
        msg.hashCode,
        n.title,
        n.body,
        NotificationDetails(
          android: AndroidNotificationDetails(ch, ch,
              importance: Importance.high, priority: Priority.high),
        ),
      );
    });
    fcmReady = true;
  } catch (e) {
    debugPrint('Firebase চালু হয়নি (নোটিফিকেশন বন্ধ থাকবে): $e');
  }
}

Future<void> saveToken(String token) async {
  await supabase.rpc('register_token', params: {'t': token});
}

Future<void> doLogout() async {
  try {
    if (fcmReady) {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) {
        await supabase.rpc('unregister_token', params: {'t': token});
      }
    }
  } catch (_) {}
  await supabase.auth.signOut();
}

Future<void> loadProfiles() async {
  final rows = await supabase.from('profiles').select('id,username,last_seen,sound');
  profiles = {
    for (final r in rows) r['id'] as String: Map<String, dynamic>.from(r)
  };
}

String nameOf(String? id) => (profiles[id]?['username'] as String?) ?? 'ইউজার';

String get myName {
  final n = profiles[myId]?['username'];
  if (n is String && n.isNotEmpty) return n;
  final user = supabase.auth.currentUser!;
  final m = user.userMetadata?['username'];
  if (m is String && m.isNotEmpty) return m;
  return (user.email ?? 'user').split('@').first;
}

// ---------------- সময় ফরম্যাট ----------------
const _mo = ['জানু', 'ফেব্রু', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টে', 'অক্টো', 'নভে', 'ডিসে'];

String _hm(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';
}

String fmtFull(dynamic iso) {
  if (iso == null) return '';
  final d = DateTime.parse(iso.toString()).toLocal();
  return '${d.day} ${_mo[d.month - 1]} ${d.year}, ${_hm(d)}';
}

String fmtShort(dynamic iso) {
  if (iso == null) return '';
  final d = DateTime.parse(iso.toString()).toLocal();
  final n = DateTime.now();
  if (d.year == n.year && d.month == n.month && d.day == n.day) return _hm(d);
  return '${d.day} ${_mo[d.month - 1]}';
}

// ---------------- অ্যাপ ----------------
class MyChatApp extends StatelessWidget {
  const MyChatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MyChat',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: supabase.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = supabase.auth.currentSession;
        return session == null ? const LoginPage() : const HomePage();
      },
    );
  }
}

// ছোট অ্যাভাটার (নামের প্রথম অক্ষর + অনলাইন সবুজ বিন্দু)
class Avatar extends StatelessWidget {
  final String name;
  final bool online;
  final double radius;
  final bool group;
  const Avatar(this.name, {super.key, this.online = false, this.radius = 24, this.group = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        CircleAvatar(
          radius: radius,
          backgroundColor: scheme.primaryContainer,
          child: group
              ? const Icon(Icons.groups)
              : Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                  style: TextStyle(fontSize: radius * 0.8, color: scheme.onPrimaryContainer)),
        ),
        if (online)
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: radius * 0.5,
              height: radius * 0.5,
              decoration: BoxDecoration(
                color: Colors.green,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.surface, width: 2),
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------- লগইন / সাইন আপ ----------------
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _username = TextEditingController();
  bool _isSignUp = false;
  bool _loading = false;

  Future<void> _submit() async {
    final email = _email.text.trim();
    final password = _password.text;
    final username = _username.text.trim();

    if (email.isEmpty || password.length < 6) {
      _msg('ইমেইল দাও এবং পাসওয়ার্ড কমপক্ষে ৬ অক্ষরের দাও');
      return;
    }
    if (_isSignUp && username.isEmpty) {
      _msg('একটা ইউজারনেম দাও');
      return;
    }

    setState(() => _loading = true);
    try {
      if (_isSignUp) {
        await supabase.auth.signUp(
          email: email,
          password: password,
          data: {'username': username},
        );
      } else {
        await supabase.auth.signInWithPassword(
          email: email,
          password: password,
        );
      }
    } on AuthException catch (e) {
      _msg(e.message);
    } catch (e) {
      _msg('কিছু একটা সমস্যা হয়েছে: $e');
    }
    if (mounted) setState(() => _loading = false);
  }

  void _msg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.chat_bubble_rounded,
                    size: 72, color: Colors.teal),
                const SizedBox(height: 8),
                Text('MyChat',
                    style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 24),
                if (_isSignUp) ...[
                  TextField(
                    controller: _username,
                    decoration: const InputDecoration(
                      labelText: 'ইউজারনেম',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'ইমেইল',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'পাসওয়ার্ড',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _loading ? null : _submit,
                    child: _loading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(_isSignUp ? 'সাইন আপ' : 'লগইন'),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _isSignUp = !_isSignUp),
                  child: Text(_isSignUp
                      ? 'আগে থেকেই অ্যাকাউন্ট আছে? লগইন করো'
                      : 'নতুন? সাইন আপ করো'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------- হোম (চ্যাট লিস্ট + সবার তালিকা) ----------------
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  RealtimeChannel? _presence;
  RealtimeChannel? _msgCh;
  StreamSubscription<String>? _tokenSub;
  List<Map<String, dynamic>> _convs = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  Future<void> _init() async {
    try {
      await loadProfiles();
    } catch (_) {}
    if (mounted) setState(() {});
    _setupPush();
    _joinPresence();
    _watchMessages();
    await _loadConvs();
    _touchSeen();
  }

  Future<void> _setupPush() async {
    if (!fcmReady) return;
    try {
      final fm = FirebaseMessaging.instance;
      await fm.requestPermission();
      final token = await fm.getToken();
      if (token != null) await saveToken(token);
      _tokenSub = fm.onTokenRefresh.listen((t) async {
        try {
          await saveToken(t);
        } catch (_) {}
      });
    } catch (e) {
      debugPrint('টোকেন সেভ হয়নি: $e');
    }
  }

  void _joinPresence() {
    final ch = supabase.channel('online-users');
    ch.onPresenceSync((_) {
      final ids = <String>{};
      for (final s in ch.presenceState()) {
        for (final p in s.presences) {
          final u = p.payload['uid'];
          if (u is String) ids.add(u);
        }
      }
      onlineUsers.value = ids;
    }).subscribe((status, error) async {
      if (status == RealtimeSubscribeStatus.subscribed) {
        await ch.track({'uid': myId});
      }
    });
    _presence = ch;
  }

  void _watchMessages() {
    _msgCh = supabase
        .channel('home-messages')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'messages',
          callback: (_) => _loadConvs(),
        )
        .subscribe();
  }

  Future<void> _touchSeen() async {
    try {
      await supabase
          .from('profiles')
          .update({'last_seen': DateTime.now().toUtc().toIso8601String()})
          .eq('id', myId);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _presence?.track({'uid': myId});
      _loadConvs();
    } else if (state == AppLifecycleState.paused) {
      _presence?.untrack();
      _touchSeen();
    }
  }

  Future<void> _loadConvs() async {
    try {
      final rows = await supabase.rpc('my_conversations');
      if (!mounted) return;
      setState(() {
        _convs = List<Map<String, dynamic>>.from(
            (rows as List).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openChat(Map<String, dynamic> c) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatPage(
          conversationId: c['id'] as String,
          title: (c['name'] as String?) ?? 'চ্যাট',
          isGroup: c['is_group'] == true,
          otherId: c['other_id'] as String?,
        ),
      ),
    );
    _loadConvs();
  }

  Future<void> _openDm(String uid) async {
    try {
      final cid = await supabase.rpc('get_or_create_dm', params: {'other': uid});
      await _openChat({
        'id': cid,
        'name': nameOf(uid),
        'is_group': false,
        'other_id': uid,
      });
    } catch (e) {
      _snack('চ্যাট খোলা যায়নি: $e');
    }
  }

  Future<void> _newGroup() async {
    final r = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (_) => const GroupCreatePage()),
    );
    if (r != null) _openChat(r);
  }

  void _snack(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tokenSub?.cancel();
    if (_presence != null) supabase.removeChannel(_presence!);
    if (_msgCh != null) supabase.removeChannel(_msgCh!);
    super.dispose();
  }

  Widget _peopleStrip() {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: onlineUsers,
      builder: (context, online, _) {
        final others = profiles.values.where((p) => p['id'] != myId).toList()
          ..sort((a, b) {
            final ao = online.contains(a['id']) ? 0 : 1;
            final bo = online.contains(b['id']) ? 0 : 1;
            if (ao != bo) return ao - bo;
            return (a['username'] as String).compareTo(b['username'] as String);
          });
        final onlineCount = others.where((p) => online.contains(p['id'])).length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('$onlineCount জন অনলাইনে',
                  style: Theme.of(context).textTheme.labelLarge),
            ),
            SizedBox(
              height: 92,
              child: others.isEmpty
                  ? const Center(child: Text('এখনো আর কেউ নেই'))
                  : ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      itemCount: others.length,
                      itemBuilder: (context, i) {
                        final p = others[i];
                        final name = p['username'] as String;
                        return InkWell(
                          onTap: () => _openDm(p['id'] as String),
                          child: Container(
                            width: 72,
                            padding: const EdgeInsets.all(6),
                            child: Column(
                              children: [
                                Avatar(name, online: online.contains(p['id'])),
                                const SizedBox(height: 4),
                                Text(name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('MyChat'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'সেটিংস',
            onPressed: () async {
              await Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const SettingsPage()));
              setState(() {});
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newGroup,
        icon: const Icon(Icons.group_add),
        label: const Text('নতুন গ্রুপ'),
      ),
      body: Column(
        children: [
          _peopleStrip(),
          const Divider(height: 1),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _convs.isEmpty
                    ? const Center(
                        child: Text('উপরে কারো নামে চাপ দিয়ে চ্যাট শুরু করো'))
                    : RefreshIndicator(
                        onRefresh: _loadConvs,
                        child: ListView.builder(
                          itemCount: _convs.length,
                          itemBuilder: (context, i) {
                            final c = _convs[i];
                            final isGroup = c['is_group'] == true;
                            final name = (c['name'] as String?) ?? 'চ্যাট';
                            final last = c['last_deleted'] == true
                                ? 'মেসেজ মুছে ফেলা হয়েছে'
                                : (c['last_content'] as String?) ?? 'নতুন চ্যাট';
                            return ValueListenableBuilder<Set<String>>(
                              valueListenable: onlineUsers,
                              builder: (context, on, _) => ListTile(
                                leading: Avatar(name,
                                    group: isGroup,
                                    online: !isGroup && on.contains(c['other_id'])),
                                title: Text(name),
                                subtitle: Text(last,
                                    maxLines: 1, overflow: TextOverflow.ellipsis),
                                trailing: Text(fmtShort(c['last_at']),
                                    style: Theme.of(context).textTheme.bodySmall),
                                onTap: () => _openChat(c),
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

// ---------------- নতুন গ্রুপ ----------------
class GroupCreatePage extends StatefulWidget {
  const GroupCreatePage({super.key});

  @override
  State<GroupCreatePage> createState() => _GroupCreatePageState();
}

class _GroupCreatePageState extends State<GroupCreatePage> {
  final _name = TextEditingController();
  final _selected = <String>{};
  bool _busy = false;

  Future<void> _create() async {
    final name = _name.text.trim();
    if (name.isEmpty || _selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('গ্রুপের নাম দাও আর কমপক্ষে একজনকে বাছো')));
      return;
    }
    setState(() => _busy = true);
    try {
      final cid = await supabase.rpc('create_group',
          params: {'gname': name, 'members': _selected.toList()});
      if (!mounted) return;
      Navigator.pop(context, {
        'id': cid,
        'name': name,
        'is_group': true,
        'other_id': null,
      });
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('গ্রুপ হয়নি: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final others = profiles.values.where((p) => p['id'] != myId).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('নতুন গ্রুপ')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _name,
              decoration: const InputDecoration(
                  labelText: 'গ্রুপের নাম', border: OutlineInputBorder()),
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final p in others)
                  CheckboxListTile(
                    value: _selected.contains(p['id']),
                    title: Text(p['username'] as String),
                    secondary: Avatar(p['username'] as String, radius: 18),
                    onChanged: (v) => setState(() {
                      v == true
                          ? _selected.add(p['id'] as String)
                          : _selected.remove(p['id']);
                    }),
                  ),
              ],
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _busy ? null : _create,
                  child: const Text('গ্রুপ বানাও'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- সেটিংস ----------------
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _name = TextEditingController(text: myName);
  String _sound = (profiles[myId]?['sound'] as String?) ?? 'default';

  void _snack(String t) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _saveName() async {
    final n = _name.text.trim();
    if (n.isEmpty) return;
    try {
      await supabase.from('profiles').update({'username': n}).eq('id', myId);
      profiles[myId]?['username'] = n;
      _snack('নাম বদলানো হয়েছে');
    } catch (e) {
      _snack('সেভ হয়নি: $e');
    }
  }

  Future<void> _setSound(String key) async {
    setState(() => _sound = key);
    try {
      await supabase.from('profiles').update({'sound': key}).eq('id', myId);
      profiles[myId]?['sound'] = key;
    } catch (e) {
      _snack('সেভ হয়নি: $e');
    }
  }

  Future<void> _test() async {
    final ch = 'msg_$_sound';
    await localNotif.show(
      9999,
      'টেস্ট নোটিফিকেশন',
      'এই সাউন্ডটা বাজবে',
      NotificationDetails(
        android: AndroidNotificationDetails(ch, ch,
            importance: Importance.high, priority: Priority.high),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('সেটিংস')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('আমার নাম', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _name,
                decoration: const InputDecoration(border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: _saveName, child: const Text('সেভ')),
          ]),
          const SizedBox(height: 24),
          Text('নোটিফিকেশন সাউন্ড',
              style: Theme.of(context).textTheme.titleMedium),
          for (final e in soundOptions.entries)
            ListTile(
              title: Text(e.value.$1),
              trailing: _sound == e.key
                  ? const Icon(Icons.check_circle, color: Colors.teal)
                  : const Icon(Icons.circle_outlined),
              onTap: () => _setSound(e.key),
            ),
          OutlinedButton.icon(
            onPressed: _test,
            icon: const Icon(Icons.volume_up),
            label: const Text('এই সাউন্ড টেস্ট করো'),
          ),
          const SizedBox(height: 24),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout, color: Colors.red),
            title: const Text('লগআউট'),
            onTap: () async {
              Navigator.pop(context);
              await doLogout();
            },
          ),
        ],
      ),
    );
  }
}

// ---------------- চ্যাট ----------------
class ChatPage extends StatefulWidget {
  final String conversationId;
  final String title;
  final bool isGroup;
  final String? otherId;

  const ChatPage({
    super.key,
    required this.conversationId,
    required this.title,
    required this.isGroup,
    this.otherId,
  });

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _controller = TextEditingController();
  late final Stream<List<Map<String, dynamic>>> _stream;
  Map<String, dynamic>? _editing;
  List<String> _memberIds = [];

  @override
  void initState() {
    super.initState();
    openConversationId = widget.conversationId;
    _stream = supabase
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', widget.conversationId)
        .order('created_at', ascending: false)
        .limit(200);
    _loadMeta();
  }

  Future<void> _loadMeta() async {
    try {
      if (widget.isGroup) {
        final rows = await supabase
            .from('conversation_members')
            .select('user_id')
            .eq('conversation_id', widget.conversationId);
        _memberIds = [for (final r in rows) r['user_id'] as String];
      } else if (widget.otherId != null) {
        final p = await supabase
            .from('profiles')
            .select('id,username,last_seen,sound')
            .eq('id', widget.otherId!)
            .single();
        profiles[widget.otherId!] = Map<String, dynamic>.from(p);
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  @override
  void dispose() {
    if (openConversationId == widget.conversationId) openConversationId = null;
    _controller.dispose();
    super.dispose();
  }

  void _snack(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final editing = _editing;
    _controller.clear();
    setState(() => _editing = null);
    try {
      if (editing != null) {
        await supabase.from('messages').update({
          'content': text,
          'edited_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', editing['id']);
      } else {
        await supabase.from('messages').insert({
          'conversation_id': widget.conversationId,
          'user_id': myId,
          'username': myName,
          'content': text,
        });
      }
    } catch (e) {
      _snack('মেসেজ যায়নি: $e');
    }
  }

  Future<void> _delete(Map<String, dynamic> m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('মেসেজ মুছবে?'),
        content: const Text('এটা সবার কাছ থেকেই মুছে যাবে।'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('না')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('মুছো')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await supabase
          .from('messages')
          .update({'deleted': true, 'content': ''}).eq('id', m['id']);
    } catch (e) {
      _snack('মোছা যায়নি: $e');
    }
  }

  void _actions(Map<String, dynamic> m) {
    if (m['deleted'] == true) return;
    final mine = m['user_id'] == myId;
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('কপি'),
              onTap: () {
                Navigator.pop(context);
                Clipboard.setData(ClipboardData(text: m['content'] ?? ''));
                _snack('কপি হয়েছে');
              },
            ),
            if (mine)
              ListTile(
                leading: const Icon(Icons.edit),
                title: const Text('এডিট'),
                onTap: () {
                  Navigator.pop(context);
                  setState(() => _editing = m);
                  _controller.text = m['content'] ?? '';
                },
              ),
            if (mine)
              ListTile(
                leading: const Icon(Icons.delete, color: Colors.red),
                title: const Text('সবার জন্য মুছো'),
                onTap: () {
                  Navigator.pop(context);
                  _delete(m);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _showMembers() {
    if (!widget.isGroup) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: double.maxFinite,
          child: ValueListenableBuilder<Set<String>>(
            valueListenable: onlineUsers,
            builder: (context, on, _) => ListView(
              shrinkWrap: true,
              children: [
                for (final id in _memberIds)
                  ListTile(
                    leading: Avatar(nameOf(id), radius: 18, online: on.contains(id)),
                    title: Text(id == myId ? '${nameOf(id)} (আমি)' : nameOf(id)),
                    subtitle: Text(on.contains(id)
                        ? 'অনলাইন'
                        : 'শেষ দেখা: ${fmtFull(profiles[id]?['last_seen'])}'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _status() {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: onlineUsers,
      builder: (context, on, _) {
        const small = TextStyle(fontSize: 12);
        if (widget.isGroup) {
          final cnt = _memberIds.where(on.contains).length;
          return Text('${_memberIds.length} জন মেম্বার · $cnt জন অনলাইন',
              style: small);
        }
        if (on.contains(widget.otherId)) {
          return const Text('অনলাইন',
              style: TextStyle(fontSize: 12, color: Colors.green));
        }
        final ls = profiles[widget.otherId]?['last_seen'];
        return Text(ls == null ? '' : 'শেষ দেখা: ${fmtFull(ls)}', style: small);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: InkWell(
          onTap: _showMembers,
          child: Row(
            children: [
              ValueListenableBuilder<Set<String>>(
                valueListenable: onlineUsers,
                builder: (context, on, _) => Avatar(widget.title,
                    radius: 18,
                    group: widget.isGroup,
                    online: !widget.isGroup && on.contains(widget.otherId)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.title,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    _status(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _stream,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('এরর: ${snapshot.error}'));
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final messages = snapshot.data!;
                if (messages.isEmpty) {
                  return const Center(
                      child: Text('এখনো কোনো মেসেজ নেই। প্রথম মেসেজটা পাঠাও!'));
                }
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: messages.length,
                  itemBuilder: (context, i) {
                    final m = messages[i];
                    return _Bubble(
                      m: m,
                      mine: m['user_id'] == myId,
                      showName: widget.isGroup,
                      onLongPress: () => _actions(m),
                    );
                  },
                );
              },
            ),
          ),
          if (_editing != null)
            Container(
              color: Theme.of(context).colorScheme.secondaryContainer,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  const Icon(Icons.edit, size: 18),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('মেসেজ এডিট করছ')),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      setState(() => _editing = null);
                      _controller.clear();
                    },
                  ),
                ],
              ),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      minLines: 1,
                      maxLines: 5,
                      decoration: InputDecoration(
                        hintText: 'মেসেজ লেখো...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _send,
                    icon: Icon(_editing != null ? Icons.check : Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final Map<String, dynamic> m;
  final bool mine;
  final bool showName;
  final VoidCallback onLongPress;

  const _Bubble({
    required this.m,
    required this.mine,
    required this.showName,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final deleted = m['deleted'] == true;
    final small = TextStyle(fontSize: 10, color: scheme.onSurfaceVariant);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          constraints:
              BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
          decoration: BoxDecoration(
            color: mine ? scheme.primaryContainer : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!mine && showName)
                Text(m['username'] ?? '',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: scheme.primary)),
              deleted
                  ? Text('এই মেসেজ মুছে ফেলা হয়েছে',
                      style: TextStyle(
                          fontSize: 14,
                          fontStyle: FontStyle.italic,
                          color: scheme.onSurfaceVariant))
                  : Text(m['content'] ?? '', style: const TextStyle(fontSize: 16)),
              const SizedBox(height: 2),
              Text(
                '${fmtFull(m['created_at'])}${m['edited_at'] != null && !deleted ? ' · সম্পাদিত' : ''}',
                style: small,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
