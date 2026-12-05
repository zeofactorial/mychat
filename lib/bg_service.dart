import 'call_notify.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:async';
import 'dart:ui';

import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'main.dart' show localNotif;

// অ্যাপ বন্ধ থাকলেও ইন্টারনেট থাকলে "অনলাইন" দেখানোর ব্যাকগ্রাউন্ড সার্ভিস
Future<void> configureBgService() async {
  if (kIsWeb) return;
  try {
    final android = localNotif.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(const AndroidNotificationChannel(
      'bg_online',
      'Online status',
      importance: Importance.low,
    ));
    await FlutterBackgroundService().configure(
      androidConfiguration: AndroidConfiguration(
        onStart: bgOnStart,
        autoStart: false,
        isForegroundMode: true,
        autoStartOnBoot: false,
        notificationChannelId: 'bg_online',
        initialNotificationTitle: 'MyChat',
        initialNotificationContent: 'Online',
        foregroundServiceNotificationId: 4711,
      ),
      iosConfiguration: IosConfiguration(autoStart: false),
    );
  } catch (_) {}
}

Future<bool> bgOnlinePref() async {
  final p = await SharedPreferences.getInstance();
  // ডিফল্ট বন্ধ: "MyChat Online" স্থায়ী নোটিফিকেশন আর আসবে না (নতুন key, যাতে আগের চালু থাকা মানও বদলে যায়)
  return p.getBool('bg_online_v2') ?? false;
}

Future<void> setBgOnline(bool on) async {
  if (kIsWeb) return;
  final p = await SharedPreferences.getInstance();
  await p.setBool('bg_online_v2', on);
  try {
    final s = FlutterBackgroundService();
    if (on) {
      if (!await s.isRunning()) await s.startService();
    } else {
      s.invoke('stop');
    }
  } catch (_) {}
}

Future<void> startBgIfEnabled() async {
  if (kIsWeb) return;
  if (await bgOnlinePref()) {
    await setBgOnline(true);
  } else {
    // আগের ভার্সন থেকে সার্ভিস চালু থাকলে বন্ধ করে নোটিফিকেশন সরাও
    await stopBgOnline();
  }
}

// অ্যাপ সামনে আছে কি না, সার্ভিসকে জানানো (সামনে থাকলে কলের নোটিফিকেশন দেখাবে না)
void bgSetFg(bool v) {
  if (kIsWeb) return;
  try {
    FlutterBackgroundService().invoke('fg', {'v': v});
  } catch (_) {}
}

Future<void> stopBgOnline() async {
  if (kIsWeb) return;
  try {
    FlutterBackgroundService().invoke('stop');
  } catch (_) {}
}

final Set<String> _ringed = {};

@pragma('vm:entry-point')
Future<void> bgOnStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  service.on('stop').listen((_) => service.stopSelf());
  try {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  } catch (_) {}
  final c = Supabase.instance.client;
  final uid = c.auth.currentUser?.id;
  if (uid == null) {
    service.stopSelf();
    return;
  }
  var appFg = true;
  service.on('fg').listen((e) => appFg = e?['v'] == true);
  // অ্যাপ বন্ধ থাকলেও (সার্ভিস চালু থাকলে) ইনকামিং কলের হেডস-আপ/ফুল-স্ক্রিন নোটিফিকেশন
  final ln = FlutterLocalNotificationsPlugin();
  try {
    await ln.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
        onDidReceiveBackgroundNotificationResponse: callNotifAction);
    await initCallChannel(ln);
  } catch (_) {}
  c
      .channel('bg-call-$uid')
      .onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'call_signals',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'to_user', value: uid),
        callback: (p) async {
          try {
            final r = p.newRecord;
            final kind = r['kind'];
            if (kind == 'cancel' || kind == 'end') {
              await ln.cancel(kCallNotifId);
              return;
            }
            if (kind != 'invite' || appFg) return;
            final pl = r['payload'];
            final name = (pl is Map ? pl['name'] : null)?.toString() ?? 'MyChat';
            final video = pl is Map && pl['video'] == true;
            final callId = r['call_id']?.toString();
            final from = r['from_user']?.toString();
            final ts = DateTime.tryParse('${r['created_at']}');
            if (ts != null && DateTime.now().toUtc().difference(ts.toUtc()).inSeconds > 40) return;
            if (callId != null && _ringed.contains(callId)) return; // একই কলের আবার-পাঠানো invite বা শেষ হওয়া কল
            await showIncomingCall(ln, name: name, video: video, callId: callId, from: from);
            // অ্যাপ সামনে না থাকলেও কলারের স্ক্রিনে "Ringing" দেখাতে রিং-সিগন্যাল পাঠাও
            if (callId != null && from != null && _ringed.add(callId)) {
              try {
                await c.from('call_signals').insert({
                  'call_id': callId,
                  'from_user': uid,
                  'to_user': from,
                  'kind': 'ringing',
                  'payload': {'type': 'ringing', 'callId': callId},
                });
              } catch (_) {}
            }
          } catch (_) {}
        },
      )
      .subscribe();
  final ch = c.channel('online-users');
  ch.subscribe((status, error) async {
    if (status == RealtimeSubscribeStatus.subscribed) {
      await ch.track({'uid': uid});
    }
  });
  Timer.periodic(const Duration(minutes: 2), (_) async {
    try {
      await c
          .from('profiles')
          .update({'last_seen': DateTime.now().toUtc().toIso8601String()}).eq('id', uid);
    } catch (_) {}
  });
}
