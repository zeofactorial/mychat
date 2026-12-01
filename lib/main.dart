import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';

final supabase = Supabase.instance.client;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  await initFcm();
  await SoundCtl.restore();
  runApp(const MyChatApp());
}

// ================= Push Notification (FCM) =================
bool fcmReady = false;

Future<void> initFcm() async {
  try {
    await Firebase.initializeApp();
    fcmReady = true;
  } catch (e) {
    debugPrint('Firebase চালু হয়নি (নোটিফিকেশন বন্ধ থাকবে): $e');
  }
}

Future<void> syncToken([String? token]) async {
  if (!fcmReady) return;
  try {
    final t = token ?? await FirebaseMessaging.instance.getToken();
    if (t == null) return;
    await supabase.rpc('register_token',
        params: {'t': t, 'ch': await SoundCtl.currentChannel()});
  } catch (e) {
    debugPrint('টোকেন সেভ হয়নি: $e');
  }
}

// ================= নোটিফিকেশন সাউন্ড =================
class SoundCtl {
  static const _ch = MethodChannel('mychat/sound');

  static const List<Map<String, String>> builtins = [
    {'key': 'pop', 'name': 'পপ (Pop)'},
    {'key': 'ding', 'name': 'ডিং (Ding)'},
    {'key': 'chime', 'name': 'চাইম (Chime)'},
    {'key': 'drop', 'name': 'ড্রপ (Drop)'},
    {'key': 'marimba', 'name': 'মারিম্বা (Marimba)'},
    {'key': 'harp', 'name': 'হার্প (Harp)'},
  ];

  static Future<String> currentChannel() async {
    final p = await SharedPreferences.getInstance();
    return p.getString('sound_channel') ?? 'msg_pop';
  }

  static Future<String> currentLabel() async {
    final p = await SharedPreferences.getInstance();
    return p.getString('sound_label') ?? 'পপ (Pop)';
  }

  static Future<void> restore() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (p.getString('sound_channel') == null) {
        await apply('raw', 'pop', 'পপ (Pop)');
      } else if (p.getString('sound_type') == 'raw') {
        await apply('raw', p.getString('sound_value') ?? 'pop',
            p.getString('sound_label') ?? 'পপ (Pop)');
      }
    } catch (e) {
      debugPrint('সাউন্ড চালু হয়নি: $e');
    }
  }

  static Future<String> apply(String type, String value, String label) async {
    final p = await SharedPreferences.getInstance();
    final old = p.getString('sound_channel');
    final id = type == 'raw'
        ? 'msg_$value'
        : 'msg_c_${DateTime.now().millisecondsSinceEpoch}';
    if (old != null && old.startsWith('msg_c_') && old != id) {
      await _ch.invokeMethod('deleteChannel', {'id': old});
    }
    await _ch.invokeMethod('createChannel',
        {'id': id, 'name': 'মেসেজ: $label', 'type': type, 'value': value});
    await p.setString('sound_channel', id);
    await p.setString('sound_type', type);
    await p.setString('sound_value', value);
    await p.setString('sound_label', label);
    return id;
  }

  static Future<void> preview(String type, String value) async {
    try {
      await _ch.invokeMethod('preview', {'type': type, 'value': value});
    } catch (_) {}
  }

  static Future<String?> pickSystem() => _ch.invokeMethod<String>('pickSystem');
  static Future<String?> pickFile() => _ch.invokeMethod<String>('pickFile');
}

// ================= অ্যাপ =================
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
        return supabase.auth.currentSession == null
            ? const LoginPage()
            : const HomePage();
      },
    );
  }
}

void showMsg(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

String hm(dynamic iso) {
  try {
    final d = DateTime.parse(iso.toString()).toLocal();
    final h = d.hour.toString().padLeft(2, '0');
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m';
  } catch (_) {
    return '';
  }
}

// ================= লগইন / সাইন আপ =================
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
    final username = _username.text.trim().toLowerCase();

    if (email.isEmpty || password.length < 6) {
      showMsg(context, 'ইমেইল দাও এবং পাসওয়ার্ড কমপক্ষে ৬ অক্ষরের দাও');
      return;
    }
    if (_isSignUp && !RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(username)) {
      showMsg(context,
          'ইউজারনেম ৩-২০ অক্ষরের হবে: ইংরেজি ছোট হাতের অক্ষর, সংখ্যা বা _ (আন্ডারস্কোর)');
      return;
    }

    setState(() => _loading = true);
    try {
      if (_isSignUp) {
        final free = await supabase
            .rpc('username_available', params: {'u': username});
        if (free != true) {
          if (mounted) showMsg(context, 'এই ইউজারনেম আগে থেকেই নেওয়া, অন্যটা দাও');
          if (mounted) setState(() => _loading = false);
          return;
        }
        await supabase.auth.signUp(
          email: email,
          password: password,
          data: {'username': username},
        );
      } else {
        await supabase.auth.signInWithPassword(email: email, password: password);
      }
    } on AuthException catch (e) {
      if (mounted) showMsg(context, e.message);
    } catch (e) {
      if (mounted) showMsg(context, 'কিছু একটা সমস্যা হয়েছে: $e');
    }
    if (mounted) setState(() => _loading = false);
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
                Text('MyChat', style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 24),
                if (_isSignUp) ...[
                  TextField(
                    controller: _username,
                    decoration: const InputDecoration(
                      labelText: 'ইউজারনেম (যেমন: rakib_01)',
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

// ================= হোম: কথোপকথনের তালিকা =================
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  StreamSubscription<String>? _tokenSub;

  final _stream = supabase
      .from('messages')
      .stream(primaryKey: ['id'])
      .order('created_at', ascending: false)
      .limit(500);

  @override
  void initState() {
    super.initState();
    _setupPush();
  }

  Future<void> _setupPush() async {
    if (!fcmReady) return;
    try {
      await FirebaseMessaging.instance.requestPermission();
      await syncToken();
      _tokenSub = FirebaseMessaging.instance.onTokenRefresh
          .listen((t) => syncToken(t));
    } catch (e) {
      debugPrint('পুশ সেটআপ হয়নি: $e');
    }
  }

  Future<void> _logout() async {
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

  @override
  void dispose() {
    _tokenSub?.cancel();
    super.dispose();
  }

  String get _me {
    final u = supabase.auth.currentUser!;
    final n = u.userMetadata?['username'];
    if (n is String && n.isNotEmpty) return n;
    return (u.email ?? 'user').split('@').first.toLowerCase();
  }

  void _open(Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final myId = supabase.auth.currentUser!.id;
    return Scaffold(
      appBar: AppBar(
        title: const Text('চ্যাট'),
        actions: [
          IconButton(
            icon: const Icon(Icons.music_note),
            tooltip: 'নোটিফিকেশন সাউন্ড',
            onPressed: () => _open(const SoundPage()),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'লগআউট',
            onPressed: _logout,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _open(const NewChatPage()),
        icon: const Icon(Icons.search),
        label: const Text('ইউজারনেম খোঁজো'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Icon(Icons.alternate_email, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('তোমার ইউজারনেম: $_me (বন্ধুকে এটা দাও)'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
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
                final convs = <String, Map<String, dynamic>>{};
                for (final m in snapshot.data!) {
                  if (m['receiver_id'] == null) continue;
                  final mine = m['user_id'] == myId;
                  final pid = (mine ? m['receiver_id'] : m['user_id']) as String;
                  convs.putIfAbsent(pid, () => m);
                }
                if (convs.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'এখনো কোনো চ্যাট নেই।\nনিচের বাটনে চেপে বন্ধুর ইউজারনেম খোঁজো।',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                final items = convs.entries.toList();
                return ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final pid = items[i].key;
                    final m = items[i].value;
                    final mine = m['user_id'] == myId;
                    final name = ((mine ? m['receiver_username'] : m['username']) ??
                            'user')
                        .toString();
                    final text = (m['content'] ?? '').toString();
                    return ListTile(
                      leading: CircleAvatar(
                        child: Text(name.isEmpty ? '?' : name[0].toUpperCase()),
                      ),
                      title: Text('@$name'),
                      subtitle: Text(
                        mine ? 'তুমি: $text' : text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Text(hm(m['created_at'])),
                      onTap: () => _open(
                          ChatPage(partnerId: pid, partnerName: name)),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ================= ইউজারনেম দিয়ে খোঁজা =================
class NewChatPage extends StatefulWidget {
  const NewChatPage({super.key});

  @override
  State<NewChatPage> createState() => _NewChatPageState();
}

class _NewChatPageState extends State<NewChatPage> {
  final _q = TextEditingController();
  Map<String, dynamic>? _found;
  bool _searched = false;
  bool _loading = false;

  Future<void> _search() async {
    final q = _q.text.trim().replaceAll('@', '');
    if (q.isEmpty) return;
    setState(() {
      _loading = true;
      _found = null;
      _searched = false;
    });
    try {
      final res = await supabase.rpc('find_user', params: {'q': q});
      if (res is List && res.isNotEmpty) {
        _found = Map<String, dynamic>.from(res.first as Map);
      }
    } catch (e) {
      if (mounted) showMsg(context, 'খোঁজা যায়নি: $e');
    }
    if (mounted) {
      setState(() {
        _loading = false;
        _searched = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ইউজারনেম খোঁজো')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: _q,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: 'হুবহু ইউজারনেম লেখো',
                prefixText: '@',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.search),
                  onPressed: _search,
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (_loading) const CircularProgressIndicator(),
            if (_found != null)
              Card(
                child: ListTile(
                  leading: CircleAvatar(
                    child: Text(_found!['username'].toString()[0].toUpperCase()),
                  ),
                  title: Text('@${_found!['username']}'),
                  subtitle: const Text('চ্যাট শুরু করতে চাপো'),
                  trailing: const Icon(Icons.chat),
                  onTap: () => Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ChatPage(
                        partnerId: _found!['id'].toString(),
                        partnerName: _found!['username'].toString(),
                      ),
                    ),
                  ),
                ),
              ),
            if (_searched && _found == null && !_loading)
              const Text('এই ইউজারনেমে কাউকে পাওয়া যায়নি।'),
          ],
        ),
      ),
    );
  }
}

// ================= ব্যক্তিগত চ্যাট =================
class ChatPage extends StatefulWidget {
  final String partnerId;
  final String partnerName;

  const ChatPage({super.key, required this.partnerId, required this.partnerName});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _controller = TextEditingController();

  final _stream = supabase
      .from('messages')
      .stream(primaryKey: ['id'])
      .order('created_at', ascending: false)
      .limit(500);

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _controller.clear();
    try {
      await supabase.from('messages').insert({
        'receiver_id': widget.partnerId,
        'content': text,
      });
    } catch (e) {
      if (mounted) showMsg(context, 'মেসেজ যায়নি: $e');
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final myId = supabase.auth.currentUser!.id;
    final pid = widget.partnerId;

    return Scaffold(
      appBar: AppBar(title: Text('@${widget.partnerName}')),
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
                final messages = snapshot.data!.where((m) {
                  return (m['user_id'] == pid && m['receiver_id'] == myId) ||
                      (m['user_id'] == myId && m['receiver_id'] == pid);
                }).toList();
                if (messages.isEmpty) {
                  return const Center(child: Text('প্রথম মেসেজটা পাঠাও!'));
                }
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: messages.length,
                  itemBuilder: (context, i) {
                    final m = messages[i];
                    return _Bubble(
                      text: (m['content'] ?? '').toString(),
                      time: hm(m['created_at']),
                      mine: m['user_id'] == myId,
                    );
                  },
                );
              },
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
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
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
                    icon: const Icon(Icons.send),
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
  final String text;
  final String time;
  final bool mine;

  const _Bubble({required this.text, required this.time, required this.mine});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints:
            BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
        decoration: BoxDecoration(
          color: mine ? scheme.primaryContainer : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(text, style: const TextStyle(fontSize: 16)),
            ),
            Text(time, style: TextStyle(fontSize: 10, color: scheme.outline)),
          ],
        ),
      ),
    );
  }
}

// ================= নোটিফিকেশন সাউন্ড বাছাই =================
class SoundPage extends StatefulWidget {
  const SoundPage({super.key});

  @override
  State<SoundPage> createState() => _SoundPageState();
}

class _SoundPageState extends State<SoundPage> {
  String _channel = 'msg_pop';
  String _label = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _channel = await SoundCtl.currentChannel();
    _label = await SoundCtl.currentLabel();
    if (mounted) setState(() {});
  }

  Future<void> _chooseBuiltin(Map<String, String> s) async {
    try {
      await SoundCtl.preview('raw', s['key']!);
      await SoundCtl.apply('raw', s['key']!, s['name']!);
      await syncToken();
      await _load();
      if (mounted) showMsg(context, 'সাউন্ড বদলানো হয়েছে: ${s['name']}');
    } catch (e) {
      if (mounted) showMsg(context, 'সাউন্ড বদলানো যায়নি: $e');
    }
  }

  Future<void> _pick(bool system) async {
    try {
      final uri = system ? await SoundCtl.pickSystem() : await SoundCtl.pickFile();
      if (uri == null) return;
      await SoundCtl.apply('uri', uri, system ? 'ফোনের সাউন্ড' : 'নিজের ফাইল');
      await SoundCtl.preview('uri', uri);
      await syncToken();
      await _load();
      if (mounted) showMsg(context, 'সাউন্ড বদলানো হয়েছে');
    } catch (e) {
      if (mounted) showMsg(context, 'সাউন্ড বদলানো যায়নি: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('নোটিফিকেশন সাউন্ড')),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('বর্তমান সাউন্ড: $_label'),
          ),
          for (final s in SoundCtl.builtins)
            ListTile(
              leading: IconButton(
                icon: const Icon(Icons.play_circle_outline),
                onPressed: () => SoundCtl.preview('raw', s['key']!),
              ),
              title: Text(s['name']!),
              trailing: _channel == 'msg_${s['key']}'
                  ? const Icon(Icons.check_circle, color: Colors.teal)
                  : null,
              onTap: () => _chooseBuiltin(s),
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.library_music),
            title: const Text('ফোনের নোটিফিকেশন সাউন্ড থেকে বাছাই'),
            trailing: _channel.startsWith('msg_c_')
                ? const Icon(Icons.check_circle, color: Colors.teal)
                : null,
            onTap: () => _pick(true),
          ),
          ListTile(
            leading: const Icon(Icons.upload_file),
            title: const Text('নিজের গান/অডিও ফাইল বাছাই'),
            subtitle: const Text('Android 10 বা তার বেশি লাগবে'),
            onTap: () => _pick(false),
          ),
        ],
      ),
    );
  }
}
