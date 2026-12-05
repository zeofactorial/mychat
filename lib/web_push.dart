import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import 'i18n.dart';
import 'main.dart';
import 'popup_banner.dart';

// Firebase Console → Project settings → "Web app" থেকে এই মানগুলো বসাও।
// খালি থাকলে ওয়েব পুশ নোটিফিকেশন বন্ধ থাকবে (অ্যাপ ঠিকঠাক চলবে)।
// একই মান web/firebase-messaging-sw.js ফাইলেও বসাতে হবে।
const webFirebaseOptions = FirebaseOptions(
  apiKey: 'AIzaSyBTJ0vj1UE-IygmI0s-oarxCPXwKZx8uWs',
  appId: '1:37709995230:web:9e6e9cbf9127835aa7764f',
  messagingSenderId: '37709995230',
  projectId: 'mychat-66cae',
);
// Firebase Console → Cloud Messaging → Web Push certificates → Key pair (public key)
const webVapidKey = 'BK5q8FEsuTEdbw04PrSTBJvEpWkbwvaUKQY8RBFtuFB0dahq5klnkHNiW0j2jkgTTkv4NdvkMcCuy2ceUnli5ik';

bool get webPushConfigured => webVapidKey.isNotEmpty && webFirebaseOptions.apiKey.isNotEmpty;
bool _webPushListening = false;

/// ওয়েব/PWA-তে পুশ চালু করে ও টোকেন সেভ করে। ask=true হলে অনুমতি চায় (আইফোনে অবশ্যই ট্যাপ থেকে)।
Future<bool> initWebPush({bool ask = false}) async {
  if (!webPushConfigured) return false;
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: webFirebaseOptions);
    final ms = FirebaseMessaging.instance;
    var st = (await ms.getNotificationSettings()).authorizationStatus;
    if (st != AuthorizationStatus.authorized && ask) {
      st = (await ms.requestPermission()).authorizationStatus;
    }
    if (st != AuthorizationStatus.authorized) return false;
    final token = await ms.getToken(vapidKey: webVapidKey);
    if (token != null && supabase.auth.currentUser != null) await saveToken(token);
    if (!_webPushListening) {
      _webPushListening = true;
      ms.onTokenRefresh.listen((tk) {
        if (supabase.auth.currentUser != null) saveToken(tk);
      });
      // অ্যাপ খোলা থাকলে সুন্দর পপআপ
      FirebaseMessaging.onMessage.listen((msg) {
        final n = msg.notification;
        final title = n?.title ?? msg.data['title']?.toString();
        final body = n?.body ?? msg.data['body']?.toString();
        if (title == null && body == null) return;
        if (openConversationId != null && msg.data['conversation_id'] == openConversationId) return;
        showMessagePopup(
          title: title ?? 'MyChat',
          body: body ?? '',
          conversationId: msg.data['conversation_id']?.toString(),
          isGroup: msg.data['is_group']?.toString() == 'true',
          otherId: (msg.data['sender_id'] ?? msg.data['user_id'])?.toString(),
        );
      });
    }
    return true;
  } catch (e) {
    debugPrint('web push: $e');
    return false;
  }
}

Future<void> enableWebPush(BuildContext context) async {
  final msg = ScaffoldMessenger.of(context);
  final ok = await initWebPush(ask: true);
  msg.showSnackBar(SnackBar(
      content: m.Text(ok
          ? t('নোটিফিকেশন চালু হয়েছে', 'Notifications enabled')
          : webPushConfigured
              ? t('অনুমতি দেওয়া হয়নি। ব্রাউজার/ফোনের সেটিংসে নোটিফিকেশন Allow করো।', 'Permission not granted. Allow notifications in browser/phone settings.')
              : t('ওয়েব পুশ এখনো সেটআপ হয়নি (Firebase Web config বাকি)', 'Web push is not configured yet'))));
}
