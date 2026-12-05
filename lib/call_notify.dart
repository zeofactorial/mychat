import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';

// ইনকামিং কলের নোটিফিকেশন: রিংটোন বারবার বাজে, ফুল-স্ক্রিন/হেডস-আপ আসে, Accept ও Decline বাটন থাকে
const kCallNotifId = 9001;
const kCallChannelId = 'incoming_call2';

const _callChannel = AndroidNotificationChannel(
  kCallChannelId,
  'Incoming calls',
  importance: Importance.max,
  sound: RawResourceAndroidNotificationSound('ringtone'),
  audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
  enableVibration: true,
);

Future<void> initCallChannel(FlutterLocalNotificationsPlugin ln) async {
  try {
    await ln
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(_callChannel);
  } catch (_) {}
}

Future<void> showIncomingCall(
  FlutterLocalNotificationsPlugin ln, {
  required String name,
  required bool video,
  String? callId,
  String? from,
}) async {
  await initCallChannel(ln);
  await ln.show(
    kCallNotifId,
    name,
    video ? '🎥 Incoming video call' : '📞 Incoming voice call',
    NotificationDetails(
      android: AndroidNotificationDetails(
        kCallChannelId,
        'Incoming calls',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.call,
        fullScreenIntent: true,
        ongoing: true,
        autoCancel: true,
        timeoutAfter: 40000,
        visibility: NotificationVisibility.public,
        sound: const RawResourceAndroidNotificationSound('ringtone'),
        audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
        additionalFlags: Int32List.fromList([4]), // FLAG_INSISTENT: রিংটোন বারবার বাজবে
        vibrationPattern: Int64List.fromList([0, 800, 600, 800, 600, 800, 600, 800]),
        color: const Color(0xFF6C4CFF),
        actions: const [
          AndroidNotificationAction('accept', 'Accept', showsUserInterface: true),
          AndroidNotificationAction('decline', 'Decline'),
        ],
      ),
    ),
    payload: jsonEncode({'type': 'call', 'call_id': callId, 'from': from}),
  );
}

// "Decline" চাপলে (অ্যাপ বন্ধ থাকলেও) কলারকে reject সিগন্যাল পাঠায়
@pragma('vm:entry-point')
Future<void> callNotifAction(NotificationResponse r) async {
  if (r.actionId != 'decline') return;
  DartPluginRegistrant.ensureInitialized();
  try {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  } catch (_) {}
  try {
    final c = Supabase.instance.client;
    final uid = c.auth.currentUser?.id;
    final pl = jsonDecode(r.payload ?? '{}') as Map;
    if (uid != null && pl['call_id'] != null && pl['from'] != null) {
      await c.from('call_signals').insert({
        'call_id': pl['call_id'],
        'from_user': uid,
        'to_user': pl['from'],
        'kind': 'reject',
        'payload': {'type': 'reject', 'callId': pl['call_id']},
      });
    }
    await FlutterLocalNotificationsPlugin().cancel(kCallNotifId);
  } catch (_) {}
}
