import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:shared_preferences/shared_preferences.dart';

import 'themes.dart';

// ---------------- ভাষা ও থিম ----------------
final appLang = ValueNotifier<String>('bn');
final appTheme = ValueNotifier<ThemeMode>(ThemeMode.light);

bool get isEn => appLang.value == 'en';

Future<void> loadSettings() async {
  final p = await SharedPreferences.getInstance();
  appLang.value = p.getString('lang') ?? 'bn';
  appTheme.value = (p.getBool('dark') ?? false) ? ThemeMode.dark : ThemeMode.light;
  appColor.value = p.getInt('theme') ?? 0;
}

Future<void> setColorTheme(int i) async {
  appColor.value = i;
  final p = await SharedPreferences.getInstance();
  await p.setInt('theme', i);
}

Future<void> setLang(String l) async {
  appLang.value = l;
  final p = await SharedPreferences.getInstance();
  await p.setString('lang', l);
}

Future<void> setDark(bool d) async {
  appTheme.value = d ? ThemeMode.dark : ThemeMode.light;
  final p = await SharedPreferences.getInstance();
  await p.setBool('dark', d);
}

String t(String bn, String en) => isEn ? en : bn;

const _bnMonths = ['জানু', 'ফেব্রু', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টে', 'অক্টো', 'নভে', 'ডিসে'];
const _enMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String moName(int i) => isEn ? _enMonths[i] : _bnMonths[i];

// বাংলা লেখাকে ইংরেজিতে বদলানোর অভিধান
const Map<String, String> _en = {
  'ডিফল্ট নোটিফিকেশন': 'Default notification',
  'রিংটোন': 'Ringtone',
  'অ্যালার্ম': 'Alarm',
  'নিঃশব্দ': 'Silent',
  'ইউজার': 'User',
  'ইমেইল দাও এবং পাসওয়ার্ড কমপক্ষে ৬ অক্ষরের দাও': 'Enter an email and a password of at least 6 characters',
  'একটা ইউজারনেম দাও': 'Enter a username',
  'কিছু একটা সমস্যা হয়েছে:': 'Something went wrong:',
  'ইউজারনেম': 'Username',
  'ইমেইল': 'Email',
  'পাসওয়ার্ড': 'Password',
  'সাইন আপ': 'Sign up',
  'লগইন': 'Log in',
  'আগে থেকেই অ্যাকাউন্ট আছে? লগইন করো': 'Already have an account? Log in',
  'নতুন? সাইন আপ করো': 'New here? Sign up',
  'চ্যাট': 'Chat',
  'চ্যাট খোলা যায়নি:': "Couldn't open chat:",
  'এখনো আর কেউ নেই': 'No one else yet',
  'এখন কেউ অনলাইনে নেই': 'Nobody is online right now',
  'সেটিংস': 'Settings',
  'নতুন গ্রুপ': 'New group',
  'মেসেজ মুছে ফেলা হয়েছে': 'Message deleted',
  'নতুন চ্যাট': 'New chat',
  'গ্রুপের নাম দাও আর কমপক্ষে একজনকে বাছো': 'Enter a group name and pick at least one member',
  'গ্রুপ হয়নি:': "Couldn't create group:",
  'গ্রুপের নাম': 'Group name',
  'গ্রুপ বানাও': 'Create group',
  'নাম বদলানো হয়েছে': 'Name updated',
  'সেভ হয়নি:': 'Not saved:',
  'টেস্ট নোটিফিকেশন': 'Test notification',
  'এই সাউন্ডটা বাজবে': 'This sound will play',
  'আমার নাম': 'My name',
  'সেভ': 'Save',
  'নোটিফিকেশন সাউন্ড': 'Notification sound',
  'এই সাউন্ড টেস্ট করো': 'Test this sound',
  'লগআউট': 'Log out',
  'মেসেজ যায়নি:': 'Message not sent:',
  'মেসেজ মুছবে?': 'Delete message?',
  'এটা সবার কাছ থেকেই মুছে যাবে।': 'It will be deleted for everyone.',
  'না': 'No',
  'মুছো': 'Delete',
  'মোছা যায়নি:': "Couldn't delete:",
  'কপি': 'Copy',
  'কপি হয়েছে': 'Copied',
  'এডিট': 'Edit',
  'সবার জন্য মুছো': 'Delete for everyone',
  'অনলাইন': 'Online',
  'শেষ দেখা:': 'Last seen:',
  'এরর:': 'Error:',
  'এখনো কোনো মেসেজ নেই। প্রথম মেসেজটা পাঠাও!': 'No messages yet. Send the first one!',
  'মেসেজ এডিট করছ': 'Editing message',
  'মেসেজ লেখো...': 'Type a message...',
  'এই মেসেজ মুছে ফেলা হয়েছে': 'This message was deleted',
};

String tr(String bn) {
  if (!isEn) return bn;
  final e = _en[bn];
  if (e != null) return e;
  final i = bn.indexOf(': ');
  if (i > 0) {
    final head = _en['${bn.substring(0, i)}:'];
    if (head != null) return '$head${bn.substring(i + 1)}';
  }
  return bn;
}

// Flutter-এর Text-এর বদলে এটা ব্যবহার হয়: ভাষা বদলালে নিজে অনুবাদ হয়ে যায়
class Text extends StatelessWidget {
  final String data;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final bool? softWrap;

  const Text(this.data,
      {super.key, this.style, this.maxLines, this.overflow, this.textAlign, this.softWrap});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: appLang,
      builder: (_, __, ___) => m.Text(tr(data),
          style: style,
          maxLines: maxLines,
          overflow: overflow,
          textAlign: textAlign,
          softWrap: softWrap),
    );
  }
}
