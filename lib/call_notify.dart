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

String _esc(String x) => x.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

// কলারের নামের প্রথম অক্ষর দিয়ে রঙিন গোল আইকন (ব্যর্থ হলে null, তখন আইকন ছাড়াই চলবে)
Future<Uint8List?> _avatarPng(String name) async {
  try {
    const s = 192.0;
    final rec = PictureRecorder();
    final c = Canvas(rec);
    c.drawCircle(
        const Offset(s / 2, s / 2),
        s / 2,
        Paint()
          ..shader = Gradient.linear(
              Offset.zero, const Offset(s, s), const [Color(0xFF7C3AED), Color(0xFFEC4899)]));
    final init = name.trim().isEmpty ? '?' : String.fromCharCodes([name.trim().runes.first]).toUpperCase();
    final pb = ParagraphBuilder(ParagraphStyle(textAlign: TextAlign.center, fontSize: 96, fontWeight: FontWeight.w700))
      ..pushStyle(TextStyle(color: const Color(0xFFFFFFFF)))
      ..addText(init);
    final para = pb.build()..layout(const ParagraphConstraints(width: s));
    c.drawParagraph(para, Offset(0, (s - para.height) / 2));
    final img = await rec.endRecording().toImage(s.toInt(), s.toInt());
    final bd = await img.toByteData(format: ImageByteFormat.png);
    return bd?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}

Future<void> showIncomingCall(
  FlutterLocalNotificationsPlugin ln, {
  required String name,
  required bool video,
  String? callId,
  String? from,
}) async {
  await initCallChannel(ln);
  final icon = await _avatarPng(name);
  await ln.show(
    kCallNotifId,
    '<b><font color="#A78BFA">${_esc(name)}</font></b>',
    video
        ? '<font color="#22C55E">🎥 Incoming video call</font> · Tap Accept to answer'
        : '<font color="#22C55E">📞 Incoming voice call</font> · Tap Accept to answer',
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
        color: const Color(0xFF7C3AED),
        colorized: true,
        subText: 'MyChat',
        largeIcon: icon == null ? null : ByteArrayAndroidBitmap(icon),
        styleInformation: const DefaultStyleInformation(true, true),
        actions: const [
          AndroidNotificationAction('accept', 'Accept', showsUserInterface: true, cancelNotification: true),
          AndroidNotificationAction('decline', 'Decline', cancelNotification: true),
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
