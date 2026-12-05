import 'battery_perm.dart';
import 'call_notify.dart';
import 'web_push.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'app_extras.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'bg_service.dart';
import 'call_service.dart';
import 'chat_page.dart';
import 'backup.dart';
import 'local_cache.dart';
import 'mint_ui.dart';
import 'backup_flow.dart';
import 'official.dart';
import 'ai_chat.dart';
import 'backup_setup.dart';
import 'config.dart';
import 'i18n.dart';
import 'group_profile.dart' show loadGroupMeta;
import 'popup_banner.dart';
import 'requests_page.dart';
import 'search_page.dart';
import 'settings_page.dart';
import 'themes.dart';
import 'ui_tabs.dart';
import 'widgets.dart';
import 'user_profile_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  await loadSettings();
  await loadUiPrefs();
  await loadLastRead();
  // লগআউট হলে ওয়েলকাম কার্ড আবার (শুধু পরের লগইনে একবার) দেখাবে
  supabase.auth.onAuthStateChange.listen((d) {
    if (d.event == AuthChangeEvent.signedOut) {
      SharedPreferences.getInstance().then((p) => p.remove('welcome_done'));
    }
  });
  await Backup.init();
  if (!kIsWeb) {
    await initFcm();
    await configureBgService();
  }
  Backup.autoIfDue();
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
  'pop': ('Pop', 'android.resource://com.rakib.mychat/raw/pop'),
  'mychat': ('MyChat', 'android.resource://com.rakib.mychat/raw/mychat_tone'),
  'bubble': ('Bubble', 'android.resource://com.rakib.mychat/raw/bubble'),
  'chime': ('Chime', 'android.resource://com.rakib.mychat/raw/chime'),
  'dingdong': ('Ding-Dong', 'android.resource://com.rakib.mychat/raw/dingdong'),
  'marimba': ('Marimba', 'android.resource://com.rakib.mychat/raw/marimba'),
  'harp': ('Harp', 'android.resource://com.rakib.mychat/raw/harp'),
  'crystal': ('Crystal', 'android.resource://com.rakib.mychat/raw/crystal'),
  'droplet': ('Droplet', 'android.resource://com.rakib.mychat/raw/droplet'),
};

// ---------- অপঠিত মেসেজ (বোল্ড) : কোন চ্যাট শেষ কখন খোলা হয়েছে ----------
final Map<String, int> lastReadMs = {};
final ValueNotifier<int> unreadTick = ValueNotifier<int>(0);

Future<void> loadLastRead() async {
  try {
    final p = await SharedPreferences.getInstance();
    for (final k in p.getKeys()) {
      if (k.startsWith('lr_') && k != 'lr_init') lastReadMs[k.substring(3)] = p.getInt(k) ?? 0;
    }
  } catch (_) {}
}

Future<void> markConvSeen(String cid, {bool force = false}) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  if (!force && now - (lastReadMs[cid] ?? 0) < 2500) return;
  lastReadMs[cid] = now;
  unreadTick.value++;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setInt('lr_$cid', now);
  } catch (_) {}
}

// নোটিফিকেশন/পপআপে ট্যাপ করলে সরাসরি ওই মানুষের ইনবক্সে ঢোকে
Future<void> openChatFromData(Map<String, dynamic> data) async {
  if (supabase.auth.currentUser == null) return;
  var cid = data['conversation_id']?.toString();
  var other = (data['sender_id'] ?? data['user_id'])?.toString();
  var isGroup = data['is_group']?.toString() == 'true';
  var title = data['title']?.toString() ?? (other != null ? nameOf(other) : 'MyChat');
  try {
    if ((cid == null || cid.isEmpty) && other != null) {
      cid = (await supabase.rpc('get_or_create_dm', params: {'other': other})).toString();
    }
    final convs = await supabase.rpc('my_conversations') as List;
    for (final c in convs) {
      if (c['id'].toString() == cid) {
        title = (c['name'] as String?) ?? title;
        isGroup = c['is_group'] == true;
        other = c['other_id'] as String?;
      }
    }
  } catch (_) {}
  if (cid == null || cid.isEmpty || openConversationId == cid) return;
  navKey.currentState?.push(MaterialPageRoute(
      builder: (_) => ChatPage(conversationId: cid!, title: title, isGroup: isGroup, otherId: isGroup ? null : other)));
}

// অ্যাপ বন্ধ/ব্যাকগ্রাউন্ডে সার্ভার শুধু data পাঠালে (notification ছাড়া) এখানে বড় টেক্সট-বক্সের মতো হেডস-আপ পপআপ দেখায়
@pragma('vm:entry-point')
Future<void> fcmBackgroundHandler(RemoteMessage msg) async {
  final type = msg.data['type']?.toString();
  if (type == 'call' || type == 'call_end') {
    final lnc = FlutterLocalNotificationsPlugin();
    await lnc.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
        onDidReceiveBackgroundNotificationResponse: callNotifAction);
    if (type == 'call_end') {
      await lnc.cancel(kCallNotifId);
    } else {
      await showIncomingCall(lnc,
          name: msg.data['title']?.toString() ?? 'MyChat',
          video: msg.data['video']?.toString() == 'true',
          callId: msg.data['call_id']?.toString(),
          from: (msg.data['caller'] ?? msg.data['from'])?.toString());
    }
    return;
  }
  if (msg.notification != null) return; // এটা সিস্টেম নিজেই দেখায়
  final title = msg.data['title']?.toString() ?? 'MyChat';
  final body = msg.data['body']?.toString() ?? '';
  final ln = FlutterLocalNotificationsPlugin();
  await ln.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
  final ch = msg.data['channel']?.toString() ?? 'msg_mychat';
  await ln.show(
    msg.hashCode,
    title,
    body,
    NotificationDetails(
      android: AndroidNotificationDetails(ch, ch,
          importance: Importance.max,
          priority: Priority.high,
          category: AndroidNotificationCategory.message,
          visibility: NotificationVisibility.public,
          styleInformation: BigTextStyleInformation(body, contentTitle: title)),
    ),
    payload: jsonEncode(msg.data),
  );
}

Future<void> initFcm() async {
  try {
    await Firebase.initializeApp();
    await localNotif.initialize(
      const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      onDidReceiveNotificationResponse: (r) {
        final pl = r.payload;
        if (pl == null || pl.isEmpty) return;
        try {
          final mp = Map<String, dynamic>.from(jsonDecode(pl) as Map);
          if (mp['type'] == 'call') {
            if (r.actionId == 'accept') CallService.I.acceptFromNotification(mp['call_id']?.toString());
            return;
          }
          openChatFromData(mp);
        } catch (_) {}
      },
      onDidReceiveBackgroundNotificationResponse: callNotifAction,
    );
    FirebaseMessaging.onBackgroundMessage(fcmBackgroundHandler);
    final android = localNotif.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    for (final e in soundOptions.entries) {
      final uri = e.value.$2;
      await android?.createNotificationChannel(AndroidNotificationChannel(
        'msg_${e.key}',
        e.value.$1,
        importance: Importance.max,
        playSound: uri != null,
        sound: uri == null ? null : UriAndroidNotificationSound(uri),
      ));
    }
    // অ্যাপ খোলা থাকলে নোটিফিকেশন নিজে দেখাতে হয়
    FirebaseMessaging.onMessage.listen((msg) {
      final mt = msg.data['type']?.toString();
      if (mt == 'call' || mt == 'call_end') return; // অ্যাপ খোলা থাকলে কল নিজের স্ক্রিনেই আসে, আলাদা পপআপ নয়
      final n = msg.notification;
      final nTitle = n?.title ?? msg.data['title']?.toString();
      final nBody = n?.body ?? msg.data['body']?.toString();
      if (nTitle == null && nBody == null) return;
      if (openConversationId != null && msg.data['conversation_id'] == openConversationId) return;
      final ch = msg.data['channel'] ?? 'msg_mychat';
      // সুন্দর পপআপ দেখাও, আর সাউন্ডের জন্য সিস্টেম নোটিফিকেশন মুহূর্তের মধ্যে সরে যাবে
      showMessagePopup(
        title: nTitle ?? 'MyChat',
        body: nBody ?? '',
        conversationId: msg.data['conversation_id']?.toString(),
        isGroup: msg.data['is_group']?.toString() == 'true',
        otherId: (msg.data['sender_id'] ?? msg.data['user_id'])?.toString(),
      );
      localNotif.show(
        msg.hashCode,
        nTitle,
        nBody,
        NotificationDetails(
          android: AndroidNotificationDetails(ch, ch,
              importance: Importance.max, priority: Priority.high, timeoutAfter: 700),
        ),
      );
    });
    fcmReady = true;
    FirebaseMessaging.onMessageOpenedApp.listen((rm) => openChatFromData(
        {...rm.data, if (rm.notification?.title != null) 'title': rm.notification!.title}));
    Future.delayed(const Duration(milliseconds: 1500), () async {
      try {
        final first = await FirebaseMessaging.instance.getInitialMessage();
        if (first != null) {
          openChatFromData(
              {...first.data, if (first.notification?.title != null) 'title': first.notification!.title});
        }
        final d = await localNotif.getNotificationAppLaunchDetails();
        final pl = d?.notificationResponse?.payload;
        if (d?.didNotificationLaunchApp == true && pl != null && pl.isNotEmpty) {
          final mp = Map<String, dynamic>.from(jsonDecode(pl) as Map);
          if (mp['type'] == 'call') {
            if (d?.notificationResponse?.actionId == 'accept') CallService.I.acceptFromNotification(mp['call_id']?.toString());
          } else {
            openChatFromData(mp);
          }
        }
      } catch (_) {}
    });
  } catch (e) {
    debugPrint('Firebase চালু হয়নি (নোটিফিকেশন বন্ধ থাকবে): $e');
  }
}

Future<void> saveToken(String token) async {
  await supabase.rpc('register_token', params: {'t': token});
}

Future<void> confirmDeleteAccount(BuildContext context) async {
  final ctrl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: m.Text(t('অ্যাকাউন্ট ডিলিট', 'Delete account')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        m.Text(t('তোমার অ্যাকাউন্ট, প্রোফাইল, মেসেজ ও স্ট্যাটাস সব মুছে যাবে। এটা আর ফেরানো যাবে না।',
            'Your account, profile, messages and statuses will be permanently deleted. This cannot be undone.')),
        const SizedBox(height: 12),
        m.Text(t('নিশ্চিত করতে DELETE লেখো:', 'Type DELETE to confirm:')),
        TextField(controller: ctrl, autofocus: true),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: m.Text(t('বাতিল', 'Cancel'))),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: () => Navigator.pop(c, ctrl.text.trim() == 'DELETE'),
          child: m.Text(t('ডিলিট করো', 'Delete')),
        ),
      ],
    ),
  );
  if (ok != true) return;
  try {
    await supabase.rpc('delete_my_account');
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: m.Text(t('ডিলিট হয়নি: $e', 'Could not delete: $e'))));
    }
    return;
  }
  try {
    await doLogout();
  } catch (_) {}
  try {
    await supabase.auth.signOut();
  } catch (_) {}
}

Future<void> doLogout() async {
  await stopBgOnline();
  try {
    if (fcmReady) {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) {
        await supabase.rpc('unregister_token', params: {'t': token});
      }
    }
  } catch (_) {}
  await Backup.reset();
  await LocalCache.clearAll();
  await Official.stop();
  await supabase.auth.signOut();
}

/// ফোনের ক্যাশ থেকে প্রোফাইল তালিকা সাথে সাথে তোলে (নেটওয়ার্ক ছাড়াই)
Future<void> loadProfilesFromCache() async {
  final uid = supabase.auth.currentUser?.id;
  if (uid == null) return;
  final c = await LocalCache.read('profiles_$uid');
  if (c is Map && profiles.isEmpty) {
    profiles = {for (final e in c.entries) e.key as String: Map<String, dynamic>.from(e.value as Map)};
  }
}

Future<void> loadProfiles() async {
  // চারটা অনুরোধ একসাথে (আগে একটার পর একটা চলত)
  Future<List<dynamic>?> opt(String cols) async {
    try {
      return await supabase.from('profiles').select(cols);
    } catch (_) {
      return null;
    }
  }

  final res = await Future.wait<List<dynamic>?>([
    supabase.from('profiles').select('id,username,last_seen,sound,avatar_url,shape'),
    opt('id,locked'),
    opt('id,avatar_public'),
    opt('id,status'),
  ]);
  final fresh = <String, Map<String, dynamic>>{
    for (final r in res[0]!) r['id'] as String: Map<String, dynamic>.from(r as Map)
  };
  for (var i = 1; i < res.length; i++) {
    for (final r in res[i] ?? const []) {
      final row = fresh[r['id']];
      if (row == null) continue;
      (r as Map).forEach((k, v) {
        if (k != 'id') row[k as String] = v;
      });
    }
  }
  profiles = fresh;
  final uid = supabase.auth.currentUser?.id;
  if (uid != null) LocalCache.write('profiles_$uid', profiles);
}

String nameOf(String? id) => (profiles[id]?['username'] as String?) ?? t('ইউজার', 'User');

String get myName {
  final n = profiles[myId]?['username'];
  if (n is String && n.isNotEmpty) return n;
  final user = supabase.auth.currentUser!;
  final um = user.userMetadata?['username'];
  if (um is String && um.isNotEmpty) return um;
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
  return '${d.day} ${moName(d.month - 1)} ${d.year}, ${_hm(d)}';
}

String fmtShort(dynamic iso) {
  if (iso == null) return '';
  final d = DateTime.parse(iso.toString()).toLocal();
  final n = DateTime.now();
  if (d.year == n.year && d.month == n.month && d.day == n.day) return _hm(d);
  return '${d.day} ${moName(d.month - 1)}';
}

// ---------------- অ্যাপ ----------------
class MyChatApp extends StatelessWidget {
  const MyChatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: appColor,
      builder: (context, _, __) => ValueListenableBuilder<ThemeMode>(
        valueListenable: appTheme,
        builder: (context, mode, _) => MaterialApp(
          title: 'MyChat',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: mode,
          navigatorKey: navKey,
          home: const AuthGate(),
        ),
      ),
    );
  }
}

/// সাইন আপের কোড যাচাই চলার সময় true
final signupHold = ValueNotifier<bool>(false);

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: signupHold,
      builder: (context, hold, _) => StreamBuilder<AuthState>(
        stream: supabase.auth.onAuthStateChange,
        builder: (context, snapshot) {
          final session = supabase.auth.currentSession;
          // সাইন আপ শেষ না হওয়া পর্যন্ত (কোড যাচাই + পাসওয়ার্ড সেট) লগইন পেজেই থাকবে
          return (session == null || hold) ? const LoginPage() : const HomePage();
        },
      ),
    );
  }
}

// ---------------- লগইন / সাইন আপ (ইমেইলে ৬ সংখ্যার কোড সহ) ----------------
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _username = TextEditingController();
  final _code = TextEditingController();
  bool _isSignUp = false;
  bool _loading = false;
  bool _verify = false;
  bool _showPw = false, _forgot = false, _fSent = false;
  final _fCode = TextEditingController();
  final _newPw = TextEditingController();
  int _cool = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _cool = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (tm) {
      if (!mounted) return tm.cancel();
      setState(() => _cool--);
      if (_cool <= 0) tm.cancel();
    });
  }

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
        // সাইন আপ: আগে ইমেইলে কোড যাবে, কোড মিললে তবেই অ্যাকাউন্ট তৈরি হবে
        await _sendCode(email, username);
      } else {
        // লগইনে কোনো ভেরিফিকেশন নেই
        await supabase.auth.signInWithPassword(email: email, password: password);
      }
    } on AuthException catch (e) {
      if (!_isSignUp && e.message.toLowerCase().contains('not confirmed')) {
        _msg(t('এই ইমেইলের সাইন আপ শেষ হয়নি। আবার সাইন আপ করো।', 'Sign up was not completed for this email. Please sign up again.'));
      } else {
        _msg(e.message);
      }
    } catch (e) {
      _msg('কিছু একটা সমস্যা হয়েছে: $e');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _sendCode(String email, String username) async {
    await supabase.auth.signInWithOtp(email: email, shouldCreateUser: true, data: {'username': username});
    if (!mounted) return;
    setState(() {
      _verify = true;
      _code.clear();
    });
    _startCooldown();
  }

  Future<void> _confirm() async {
    final code = _code.text.trim();
    if (code.length < 6) {
      _msg(t('ইমেইলে আসা কোডটা দাও', 'Enter the code from your email'));
      return;
    }
    setState(() => _loading = true);
    signupHold.value = true;
    try {
      final r = await supabase.auth.verifyOTP(type: OtpType.email, email: _email.text.trim(), token: code);
      final u = r.user ?? supabase.auth.currentUser;
      if (u == null) throw const AuthException('Verification failed');
      final age = DateTime.now().toUtc().difference(DateTime.parse(u.createdAt).toUtc());
      if (age > const Duration(minutes: 15)) {
        // এই ইমেইলে অ্যাকাউন্ট আগেই ছিল: পাসওয়ার্ড বদলাবো না
        await supabase.auth.signOut();
        if (mounted) {
          setState(() {
            _verify = false;
            _isSignUp = false;
          });
        }
        _msg(t('এই ইমেইলে আগেই অ্যাকাউন্ট আছে, লগইন করো', 'An account already exists for this email. Please log in.'));
      } else {
        try {
          await supabase.auth.updateUser(UserAttributes(
              password: _password.text, data: {'username': _username.text.trim()}));
        } catch (e) {
          await supabase.auth.signOut();
          rethrow;
        }
      }
    } on AuthException catch (e) {
      _msg(e.message);
    } catch (e) {
      _msg('কিছু একটা সমস্যা হয়েছে: $e');
    }
    signupHold.value = false;
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _resend() async {
    try {
      await supabase.auth.signInWithOtp(
          email: _email.text.trim(), shouldCreateUser: true, data: {'username': _username.text.trim()});
      _startCooldown();
    } on AuthException catch (e) {
      _msg(e.message);
    }
  }

  void _msg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: m.Text(text)));
  }

  Future<void> _forgotSend() async {
    final e = _email.text.trim();
    if (e.isEmpty || !e.contains('@')) {
      _msg(t('ইমেইল দাও', 'Enter your email'));
      return;
    }
    setState(() => _loading = true);
    try {
      await supabase.auth.resetPasswordForEmail(e);
      if (mounted) setState(() => _fSent = true);
      _startCooldown();
    } on AuthException catch (x) {
      _msg(x.message);
    } catch (x) {
      _msg('$x');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _forgotConfirm() async {
    final code = _fCode.text.trim(), np = _newPw.text;
    if (code.length < 6 || np.length < 6) {
      _msg(t('কোড আর কমপক্ষে ৬ অক্ষরের নতুন পাসওয়ার্ড দাও', 'Enter the code and a new password (min 6 characters)'));
      return;
    }
    setState(() => _loading = true);
    signupHold.value = true;
    try {
      await supabase.auth.verifyOTP(type: OtpType.recovery, email: _email.text.trim(), token: code);
      await supabase.auth.updateUser(UserAttributes(password: np));
      await supabase.auth.signOut();
      _msg(t('পাসওয়ার্ড বদলানো হয়েছে। নতুন পাসওয়ার্ড দিয়ে লগইন করো।', 'Password changed. Log in with your new password.'));
      if (mounted) {
        setState(() {
          _forgot = false;
          _fSent = false;
          _fCode.clear();
          _newPw.clear();
          _password.clear();
        });
      }
    } on AuthException catch (x) {
      _msg(x.message);
      try {
        await supabase.auth.signOut();
      } catch (_) {}
    } catch (x) {
      _msg('$x');
      try {
        await supabase.auth.signOut();
      } catch (_) {}
    }
    signupHold.value = false;
    if (mounted) setState(() => _loading = false);
  }

  Widget _forgotForm() {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text(t('পাসওয়ার্ড রিসেট', 'Reset password'), style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 12),
      TextField(
        controller: _email,
        enabled: !_fSent,
        keyboardType: TextInputType.emailAddress,
        decoration: InputDecoration(labelText: tr('ইমেইল'), border: const OutlineInputBorder()),
      ),
      const SizedBox(height: 12),
      if (!_fSent)
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _loading ? null : _forgotSend,
            child: m.Text(t('কোড পাঠাও', 'Send code')),
          ),
        )
      else ...[
        m.Text(t('ইমেইলে ৬ সংখ্যার কোড পাঠানো হয়েছে', 'We emailed you a code'), textAlign: TextAlign.center),
        const SizedBox(height: 8),
        TextField(
          controller: _fCode,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: 8,
          style: const TextStyle(fontSize: 24, letterSpacing: 6),
          decoration: InputDecoration(labelText: t('কোড', 'Code'), border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: _newPw,
          obscureText: !_showPw,
          decoration: InputDecoration(
            labelText: t('নতুন পাসওয়ার্ড', 'New password'),
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: Icon(_showPw ? Icons.visibility_off : Icons.visibility),
              onPressed: () => setState(() => _showPw = !_showPw),
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _loading ? null : _forgotConfirm,
            child: m.Text(t('পাসওয়ার্ড বদলাও', 'Change password')),
          ),
        ),
        TextButton(
          onPressed: _cool > 0 || _loading ? null : _forgotSend,
          child: m.Text(_cool > 0 ? t('আবার পাঠাও ($_cool সে.)', 'Resend ($_cool s)') : t('আবার কোড পাঠাও', 'Resend code')),
        ),
      ],
      TextButton(
        onPressed: () => setState(() {
          _forgot = false;
          _fSent = false;
        }),
        child: m.Text(t('পেছনে যাও', 'Back')),
      ),
    ]);
  }

  Widget _verifyForm() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(t('ইমেইল যাচাই করো', 'Verify your email'),
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        m.Text(
          '${t('৬ সংখ্যার কোড পাঠানো হয়েছে:', 'We sent a code to:')}\n${_email.text.trim()}',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _code,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: 8,
          style: const TextStyle(fontSize: 26, letterSpacing: 6),
          decoration: InputDecoration(
            labelText: t('কোড', 'Code'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _loading ? null : _confirm,
            child: Text(t('নিশ্চিত করো', 'Confirm')),
          ),
        ),
        TextButton(
          onPressed: _cool > 0 ? null : _resend,
          child: Text(_cool > 0
              ? t('আবার পাঠাও ($_cool সে.)', 'Resend ($_cool s)')
              : t('আবার কোড পাঠাও', 'Resend code')),
        ),
        TextButton(
          onPressed: () => setState(() => _verify = false),
          child: Text(t('পেছনে যাও', 'Back')),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = curColor;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      gradient: a.grad,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                            color: a.c1.withValues(alpha: .4),
                            blurRadius: 24,
                            offset: const Offset(0, 10))
                      ],
                    ),
                    child: const Icon(Icons.chat_bubble_rounded,
                        size: 44, color: Colors.white),
                  ),
                  const SizedBox(height: 12),
                  Text('MyChat', style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 24),
                  if (_forgot)
                    _forgotForm()
                  else if (_verify)
                    _verifyForm()
                  else ...[
                    if (_isSignUp) ...[
                      TextField(
                        controller: _username,
                        decoration: InputDecoration(
                          labelText: tr('ইউজারনেম'),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        labelText: tr('ইমেইল'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _password,
                      obscureText: !_showPw,
                      decoration: InputDecoration(
                        labelText: tr('পাসওয়ার্ড'),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: Icon(_showPw ? Icons.visibility_off : Icons.visibility),
                          onPressed: () => setState(() => _showPw = !_showPw),
                        ),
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
                    if (!_isSignUp)
                      TextButton(
                        onPressed: () => setState(() {
                          _forgot = true;
                          _fSent = false;
                        }),
                        child: m.Text(t('পাসওয়ার্ড ভুলে গেছ?', 'Forgot password?')),
                      ),
                    TextButton(
                      onPressed: () => setState(() => _isSignUp = !_isSignUp),
                      child: Text(_isSignUp
                          ? 'আগে থেকেই অ্যাকাউন্ট আছে? লগইন করো'
                          : 'নতুন? সাইন আপ করো'),
                    ),
                  ],
                ],
              ),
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
  RealtimeChannel? _reqCh;
  int _reqCount = 0;
  StreamSubscription<String>? _tokenSub;
  List<Map<String, dynamic>> _convs = [];
  bool _loading = true;
  Set<String> _pins = {};
  int _tab = 0;
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  StreamSubscription? _shareSub;
  Map<String, int> _hidden = {};
  Map<String, int> _unread = {};
  String _q = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unreadTick.addListener(_loadUnread);
    _initWelcome();
    if (kIsWeb) {
      initWebPush();
      final cq = Uri.base.queryParameters['c'];
      if (cq != null && cq.isNotEmpty) {
        Future.delayed(const Duration(milliseconds: 1500), () => openChatFromData({'conversation_id': cq}));
      }
    }
    _initShareIntent();
    _loadPins();
    _init();
  }

  Future<void> _init() async {
    // ১) ফোনে জমা থাকা প্রোফাইল ও চ্যাট লিস্ট সাথে সাথে দেখাও
    try {
      await loadProfilesFromCache();
      final c = await LocalCache.read('convs_$myId');
      if (c is List && c.isNotEmpty && _convs.isEmpty) {
        _convs = c.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _loading = false;
      }
    } catch (_) {}
    if (mounted) setState(() {});
    // ২) নতুন তথ্য পেছনে আসতে থাকবে, স্ক্রিন আটকাবে না
    _setupPush();
    _joinPresence();
    _watchMessages();
    _watchRequests();
    CallService.I.start();
    Official.init();
    loadProfiles().then((_) {
      if (mounted) setState(() {});
    }).catchError((_) {});
    await _loadConvs();
    _touchSeen();
    startBgIfEnabled();
    // কল/মেসেজ ঠিকমতো পেতে ব্যাকগ্রাউন্ডে চালু রাখার অনুমতি চাও
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) askBatteryExemption(context);
    });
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

  Future<void> _loadReqCount() async {
    try {
      final rows = await supabase
          .from('chat_requests')
          .select('id')
          .eq('to_user', myId)
          .eq('status', 'pending');
      var n = (rows as List).length;
      try {
        final pn = await supabase.from('post_notifs').select('id').eq('to_user', myId).eq('seen', false);
        n += (pn as List).length;
      } catch (_) {}
      if (mounted) setState(() => _reqCount = n);
    } catch (_) {}
  }

  void _watchRequests() {
    _loadReqCount();
    supabase
        .channel('home-postnotifs')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'post_notifs',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'to_user', value: myId),
          callback: (p) {
            _loadReqCount();
            final r = p.newRecord;
            showMessagePopup(title: nameOf(r['from_user'] as String?), body: notifText(r));
          },
        )
        .subscribe();
    _reqCh = supabase
        .channel('home-requests')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'chat_requests',
          callback: (p) {
            _loadReqCount();
            final r = p.newRecord;
            if (p.eventType == PostgresChangeEvent.insert && r['to_user'] == myId) {
              showMessagePopup(
                  title: nameOf(r['from_user'] as String?),
                  body: t('তোমাকে চ্যাট রিকোয়েস্ট পাঠিয়েছে', 'sent you a chat request'));
            }
          },
        )
        .subscribe();
  }

  Future<void> _openRequests() async {
    final r = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (_) => const RequestsPage()),
    );
    _loadReqCount();
    _loadConvs();
    if (r == null) return;
    if (r['open_dm'] == true) {
      _openDm(r['other_id'] as String);
    } else {
      _openChat(r);
    }
  }

  Future<void> _touchSeen() async {
    if (!privSeen.value) return;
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
      bgSetFg(true);
      if (!kIsWeb) localNotif.cancel(9001);
      CallService.I.refresh();
      _loadConvs();
    } else if (state == AppLifecycleState.paused) {
      bgSetFg(false);
      _touchSeen();
    }
  }

  Future<void> _loadUnread([List? convs]) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (convs != null && p.getBool('lr_init') != true) {
        for (final c in convs) {
          await markConvSeen(c['id'].toString(), force: true);
        }
        await p.setBool('lr_init', true);
      }
      final since = DateTime.now().toUtc().subtract(const Duration(days: 14)).toIso8601String();
      final rows = await supabase
          .from('messages')
          .select('conversation_id,created_at')
          .neq('user_id', myId)
          .gt('created_at', since)
          .order('created_at', ascending: false)
          .limit(1500);
      final mp = <String, int>{};
      for (final r in rows as List) {
        final k = r['conversation_id'].toString();
        final ms = DateTime.tryParse('${r['created_at']}')?.millisecondsSinceEpoch ?? 0;
        if (ms > (lastReadMs[k] ?? 0)) mp[k] = (mp[k] ?? 0) + 1;
      }
      if (mounted) setState(() => _unread = mp);
    } catch (_) {}
  }

  bool _welcome = false;

  Future<void> _initWelcome() async {
    final p = await SharedPreferences.getInstance();
    if (p.getBool('welcome_done') != true) {
      await p.setBool('welcome_done', true);
      if (mounted) setState(() => _welcome = true);
    }
  }

  // চ্যাট তালিকার নাম: RPC-র নাম না থাকলে প্রোফাইলের নাম
  String _convName(Map<String, dynamic> c) {
    final cn = c['name'] as String?;
    if (cn != null && cn.isNotEmpty) return cn;
    final pn = profiles[c['other_id']]?['username'] as String?;
    if (c['is_group'] != true && pn != null && pn.isNotEmpty) return pn;
    return c['is_group'] == true ? t('গ্রুপ', 'Group') : t('চ্যাট', 'Chat');
  }

  Future<void> _loadConvs() async {
    try {
      final rows = await supabase.rpc('my_conversations');
      _loadUnread(rows as List);
      if ((rows as List).any((c) => c['is_group'] != true && profiles[c['other_id']]?['username'] == null)) {
        try {
          await loadProfiles();
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _convs = List<Map<String, dynamic>>.from(
            (rows as List).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
      LocalCache.write('convs_$myId', _convs);
      loadGroupMeta();
      _loadCircleAndReqs();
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
          title: _convName(c),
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
    unreadTick.removeListener(_loadUnread);
    _shareSub?.cancel();
    _tokenSub?.cancel();
    CallService.I.stop();
    if (_presence != null) supabase.removeChannel(_presence!);
    if (_msgCh != null) supabase.removeChannel(_msgCh!);
    if (_reqCh != null) supabase.removeChannel(_reqCh!);
    super.dispose();
  }

  // অন্য অ্যাপ থেকে শেয়ার করা ছবি/ভিডিও/ফাইল/টেক্সট
  void _initShareIntent() {
    void handle(List<SharedMediaFile> v) {
      if (v.isEmpty || supabase.auth.currentUser == null) return;
      navKey.currentState?.push(MaterialPageRoute(builder: (_) => ShareTargetPage(items: v)));
      ReceiveSharingIntent.instance.reset();
    }

    if (kIsWeb) return;
    try {
      ReceiveSharingIntent.instance.getInitialMedia().then(handle);
      _shareSub = ReceiveSharingIntent.instance.getMediaStream().listen(handle);
    } catch (_) {}
  }

  bool _isHidden(Map<String, dynamic> c) {
    final h = _hidden[c['id'].toString()];
    if (h == null) return false;
    final ms = DateTime.tryParse('${c['last_at']}')?.millisecondsSinceEpoch ?? 0;
    return ms <= h;
  }

  Future<void> _deleteChat(Map<String, dynamic> c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: m.Text(t('চ্যাট ডিলিট করবে?', 'Delete this chat?')),
        content: m.Text(t('এই চ্যাট তোমার তালিকা থেকে সরে যাবে। নতুন মেসেজ এলে আবার দেখা যাবে।',
            'It will be removed from your list. It will reappear if a new message arrives.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: m.Text(t('না', 'No'))),
          TextButton(onPressed: () => Navigator.pop(d, true), child: m.Text(t('ডিলিট', 'Delete'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _hidden[c['id'].toString()] = DateTime.now().millisecondsSinceEpoch);
    final p = await SharedPreferences.getInstance();
    await p.setString('hidden_chats', jsonEncode(_hidden));
  }

  void _chatMenu(Map<String, dynamic> c) {
    final pinned = _pins.contains(c['id']);
    showModalBottomSheet(
      context: context,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: Icon(pinned ? Icons.push_pin_outlined : Icons.push_pin),
            title: m.Text(pinned ? t('পিন সরাও', 'Unpin chat') : t('চ্যাট পিন করো', 'Pin chat')),
            onTap: () {
              Navigator.pop(s);
              _togglePin(c['id'] as String);
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: Colors.red),
            title: m.Text(t('চ্যাট ডিলিট করো', 'Delete chat'), style: const TextStyle(color: Colors.red)),
            onTap: () {
              Navigator.pop(s);
              _deleteChat(c);
            },
          ),
        ]),
      ),
    );
  }

  Future<void> _loadPins() async {
    final p = await SharedPreferences.getInstance();
    final hs = p.getString('hidden_chats');
    if (hs != null) {
      try {
        _hidden = (jsonDecode(hs) as Map).map((k, v) => MapEntry('$k', (v as num).toInt()));
      } catch (_) {}
    }
    if (mounted) setState(() => _pins = (p.getStringList('pins') ?? <String>[]).toSet());
  }

  Future<void> _togglePin(String id) async {
    setState(() => _pins.contains(id) ? _pins.remove(id) : _pins.add(id));
    final p = await SharedPreferences.getInstance();
    await p.setStringList('pins', _pins.toList());
    _snack(_pins.contains(id) ? t('চ্যাট পিন করা হয়েছে', 'Chat pinned') : t('পিন সরানো হয়েছে', 'Chat unpinned'));
  }

  Future<void> _search() async {
    final uid = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const UserSearchPage()),
    );
    if (uid != null) _startOrRequest(uid);
  }

  // আগে থেকে চ্যাট থাকলে সরাসরি খোলে, না থাকলে রিকোয়েস্ট পাঠায়
  Future<void> _startOrRequest(String uid) async {
    final exists = _convs.any((c) => c['is_group'] != true && c['other_id'] == uid);
    if (exists) return _openDm(uid);
    try {
      final res = await supabase.rpc('send_chat_request', params: {'other': uid});
      switch (res) {
        case 'accepted':
          _openDm(uid);
        case 'sent':
          _snack(t('রিকোয়েস্ট পাঠানো হয়েছে। গ্রহণ করলে চ্যাট করতে পারবে।',
              'Request sent. You can chat once it is accepted.'));
        case 'pending':
          _snack(t('রিকোয়েস্ট আগেই পাঠানো আছে, অপেক্ষা করো।', 'Request already sent, please wait.'));
        case 'incoming':
          _snack(t('সে তোমাকে রিকোয়েস্ট পাঠিয়েছে, নোটিফিকেশনে গিয়ে গ্রহণ করো।',
              'They already sent you a request. Accept it in Notifications.'));
        default:
          _snack('$res');
      }
    } catch (e) {
      _snack('$e');
    }
  }

  Widget _sectionHeader(IconData icon, String title) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
        child: Row(children: [
          Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          m.Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        ]),
      );

  Widget _tile(Map<String, dynamic> c) {
    final isGroup = c['is_group'] == true;
    final name = _convName(c);
    final last = c['last_deleted'] == true
        ? t('মেসেজ মুছে ফেলা হয়েছে', 'Message deleted')
        : (c['last_content'] as String?) ?? t('নতুন চ্যাট', 'New chat');
    final pinned = _pins.contains(c['id']);
    final hint = Theme.of(context).hintColor;
    final un = _unread[c['id'].toString()] ?? 0;
    return ValueListenableBuilder<Set<String>>(
      valueListenable: onlineUsers,
      builder: (context, on, _) => InkWell(
        onTap: () => _openChat(c),
        onLongPress: () => _chatMenu(c),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Row(children: [
            Avatar(name,
                uid: c['other_id'] as String?,
                gid: isGroup ? c['id'].toString() : null,
                group: isGroup,
                online: !isGroup && on.contains(c['other_id']),
                radius: 28),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                m.Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 17, fontWeight: un > 0 ? FontWeight.w800 : FontWeight.w600)),
                const SizedBox(height: 2),
                m.Text(last,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: un > 0
                        ? TextStyle(color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.w700)
                        : TextStyle(color: hint)),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              m.Text(fmtShort(c['last_at']),
                  style: TextStyle(fontSize: 12, color: hint, fontWeight: un > 0 ? FontWeight.w700 : null)),
              if (un > 0)
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary, borderRadius: BorderRadius.circular(10)),
                  child: m.Text(un > 99 ? '99+' : '$un',
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                ),
              if (pinned) Icon(Icons.star, size: 16, color: Theme.of(context).colorScheme.primary),
            ]),
          ]),
        ),
      ),
    );
  }

  void _onlineSheet(List<Map<String, dynamic>> others) {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final p in others)
            ListTile(
              leading: Avatar(p['username'] as String, uid: p['id'] as String, online: true),
              title: m.Text(p['username'] as String),
              onTap: () {
                Navigator.pop(context);
                _startOrRequest(p['id'] as String);
              },
            ),
        ]),
      ),
    );
  }

  Set<String> _circleIds = {};
  List<Map<String, dynamic>> _msgReqs = [];

  Future<void> _loadCircleAndReqs() async {
    try {
      final r = await supabase.rpc('my_circle');
      _circleIds = {for (final x in (r as List)) (x is Map ? x.values.first : x).toString()};
    } catch (_) {}
    try {
      final rows = await supabase
          .from('chat_requests')
          .select()
          .eq('to_user', myId)
          .eq('status', 'pending')
          .order('created_at', ascending: false);
      _msgReqs = [for (final x in rows) Map<String, dynamic>.from(x)];
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _answerReq(Map<String, dynamic> r, bool ok) async {
    try {
      if (ok) {
        await supabase.rpc('accept_request_deliver', params: {'rid': '${r['id']}'});
      } else {
        await supabase.rpc('decline_chat_request', params: {'rid': r['id']});
      }
    } catch (_) {}
    await _loadCircleAndReqs();
    _loadConvs();
  }

  Widget _reqTile(Map<String, dynamic> r) {
    final uid = r['from_user'] as String;
    final msg = (r['first_message'] ?? '').toString().trim();
    return ListTile(
      leading: Avatar(nameOf(uid), uid: uid),
      title: m.Text(nameOf(uid)),
      subtitle: m.Text(msg.isEmpty ? t('সার্কেল রিকোয়েস্ট', 'Circle request') : '${t('মেসেজ রিকোয়েস্ট', 'Message request')}: $msg',
          maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => UserProfilePage(uid: uid))),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(icon: const Icon(Icons.close), onPressed: () => _answerReq(r, false)),
        IconButton(icon: const Icon(Icons.check_circle), onPressed: () => _answerReq(r, true)),
      ]),
    );
  }

  /// সার্কেলের যারা এখন অনলাইনে, শুধু তাদের আইডি (নিজের শেপ অনুযায়ী)
  Widget _onlineCard() {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: onlineUsers,
      builder: (context, online, _) {
        final others = profiles.values
            .where((p) => p['id'] != myId && online.contains(p['id']) && _circleIds.contains(p['id']))
            .toList()
          ..sort((a, b) => (a['username'] as String).compareTo(b['username'] as String));
        if (others.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final p in others)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(30),
                    onTap: () => _startOrRequest(p['id'] as String),
                    child: Avatar(p['username'] as String, uid: p['id'] as String, online: true, radius: 26),
                  ),
                ),
            ]),
          ),
        );
      },
    );
  }

  Widget _title(String text, {List<Widget> actions = const [], Widget? leading}) => Padding(
        padding: EdgeInsets.fromLTRB(leading == null ? 20 : 6, 12, 8, 4),
        child: Row(children: [
          if (leading != null) leading,
          Expanded(
            child: m.Text(text,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          ),
          ...actions,
        ]),
      );

  Widget _chatsTab(List<Map<String, dynamic>> visible) {
    final q = _q.trim().toLowerCase();
    final list = visible
        .where((c) => q.isEmpty || ((c['name'] as String?) ?? '').toLowerCase().contains(q))
        .toList();
    final pinned = list.where((c) => _pins.contains(c['id'])).toList();
    final recent = list.where((c) => !_pins.contains(c['id'])).toList();
    return RefreshIndicator(
      onRefresh: _loadConvs,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 90),
        children: [
          _title('MyChat',
              leading: IconButton(
                  icon: const Icon(Icons.menu), onPressed: () => _scaffoldKey.currentState?.openDrawer()),
              actions: [
            IconButton(
              tooltip: t('নোটিফিকেশন', 'Notifications'),
              onPressed: _openRequests,
              icon: Badge(
                isLabelVisible: _reqCount > 0,
                backgroundColor: Colors.red,
                textColor: Colors.white,
                label: m.Text('$_reqCount'),
                child: const Icon(Icons.notifications_none),
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'group') _newGroup();
                if (v == 'settings') setState(() => _tab = 3);
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'group', child: m.Text(t('নতুন গ্রুপ', 'New group'))),
                PopupMenuItem(value: 'settings', child: m.Text(t('সেটিংস', 'Settings'))),
              ],
            ),
          ]),
          const BackupBar(),
          if (_welcome) const WelcomeCard(),
          _onlineCard(),
          if (q.isEmpty || 'mychat'.contains(q)) const OfficialTile(),
          if (q.isEmpty || 'mychat ai'.contains(q)) const AiChatTile(),
          if (pinned.isNotEmpty) ...[
            _sectionHeader(Icons.push_pin, t('পিন করা চ্যাট', 'Pinned Chats')),
            for (final c in pinned) _tile(c),
          ],
          _sectionHeader(Icons.access_time, t('সাম্প্রতিক চ্যাট', 'Recent Chats')),
          for (final r in _msgReqs) _reqTile(r),
          if (recent.isEmpty && _msgReqs.isEmpty)
            EmptyArt(
                icon: Icons.chat_bubble_rounded,
                title: t('এখনো কোনো চ্যাট নেই', 'No chats yet'),
                subtitle: t('ইউজারনেম সার্চ করো, অথবা অনলাইনে থাকা কারো ছবিতে চাপো।',
                    'Search a username, or tap someone who is online.'))
          else
            for (final c in recent) _tile(c),
        ],
      ),
    );
  }

  Widget _groupsTab(List<Map<String, dynamic>> visible) {
    final groups = visible.where((c) => c['is_group'] == true).toList();
    return ListView(
      padding: const EdgeInsets.only(bottom: 90),
      children: [
        _title(t('সার্কেল', 'Circle')),
        if (groups.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: m.Text(t('এখনো কোনো গ্রুপ নেই। নিচের বাটনে চেপে নতুন গ্রুপ বানাও।',
                'No groups yet. Tap the button below to create one.'),
                textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).hintColor)),
          ),
        for (final c in groups) _tile(c),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // শুধু যাদের সাথে মেসেজ হয়েছে (বা গ্রুপ) তারাই তালিকায় থাকবে
    final visible = _convs
        .where((c) =>
            (c['is_group'] == true || c['last_content'] != null || c['last_deleted'] == true) && !_isHidden(c))
        .toList();
    return ValueListenableBuilder<String>(
      valueListenable: appLang,
      builder: (context, _, __) => PopScope(
        canPop: _tab == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(() => _tab = 0);
        },
        child: Scaffold(
        key: _scaffoldKey,
        drawer: AppDrawer(onSettings: () => setState(() => _tab = 3)),
        body: Stack(children: [
          const Positioned.fill(child: MintBg()),
          SafeArea(
          child: IndexedStack(index: _tab, children: [
            _loading ? const Center(child: CircularProgressIndicator()) : _chatsTab(visible),
            _groupsTab(visible),
            const StatusTab(),
            const SettingsHub(),
          ]),
        )]),
        floatingActionButton: _tab == 0
            ? FloatingActionButton(onPressed: _search, child: const Icon(Icons.add))
            : _tab == 1
                ? FloatingActionButton(onPressed: _newGroup, child: const Icon(Icons.group_add))
                : null,
        bottomNavigationBar: _floatNav(NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: [
            NavigationDestination(
                icon: const Icon(Icons.chat_bubble_outline),
                selectedIcon: const Icon(Icons.chat_bubble),
                label: t('চ্যাট', 'Chats')),
            NavigationDestination(
                icon: const Icon(Icons.bubble_chart_outlined),
                selectedIcon: const Icon(Icons.bubble_chart),
                label: t('সার্কেল', 'Circle')),
            NavigationDestination(
                icon: const Icon(Icons.schedule),
                selectedIcon: const Icon(Icons.schedule),
                label: t('স্ট্যাটাস', 'Status')),
            NavigationDestination(
                icon: const Icon(Icons.settings_outlined),
                selectedIcon: const Icon(Icons.settings),
                label: t('সেটিংস', 'Settings')),
          ],
        )),
      )),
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
  Set<String>? _contacts;

  @override
  void initState() {
    super.initState();
    _loadContacts();
  }

  Future<void> _loadContacts() async {
    try {
      final rows = await supabase.rpc('my_conversations');
      final s = <String>{};
      for (final r in (rows as List)) {
        if (r['is_group'] != true && r['other_id'] != null) s.add(r['other_id'] as String);
      }
      if (mounted) setState(() => _contacts = s);
    } catch (_) {
      if (mounted) setState(() => _contacts = <String>{});
    }
  }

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
    final others = profiles.values
        .where((p) => p['id'] != myId && (_contacts?.contains(p['id']) ?? false))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('নতুন গ্রুপ')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _name,
              decoration: InputDecoration(
                  labelText: tr('গ্রুপের নাম'), border: OutlineInputBorder()),
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                if (_contacts != null && others.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: m.Text(t(
                        'যাদের সাথে চ্যাট চালু আছে শুধু তাদেরই গ্রুপে যোগ করা যাবে। আগে কাউকে চ্যাট রিকোয়েস্ট পাঠাও।',
                        'You can only add people you already chat with. Send a chat request first.')),
                  ),
                for (final p in others)
                  CheckboxListTile(
                    value: _selected.contains(p['id']),
                    title: Text(p['username'] as String),
                    secondary: Avatar(p['username'] as String, uid: p['id'] as String, radius: 18),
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


/// নিচের নেভিগেশন বার: গোল কোণা, ভাসমান কার্ডের মতো
Widget _floatNav(Widget nav) => Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Material(
        elevation: 6,
        shadowColor: Colors.black26,
        borderRadius: BorderRadius.circular(30),
        clipBehavior: Clip.antiAlias,
        child: nav,
      ),
    );
