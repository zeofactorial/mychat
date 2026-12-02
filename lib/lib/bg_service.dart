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
  return p.getBool('bg_online') ?? true;
}

Future<void> setBgOnline(bool on) async {
  final p = await SharedPreferences.getInstance();
  await p.setBool('bg_online', on);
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
  if (await bgOnlinePref()) await setBgOnline(true);
}

Future<void> stopBgOnline() async {
  try {
    FlutterBackgroundService().invoke('stop');
  } catch (_) {}
}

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
