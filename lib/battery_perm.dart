import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n.dart';

const _ch = MethodChannel('mychat/app');

/// ব্যাটারি অপটিমাইজেশন থেকে ছাড় (Unrestricted) পাওয়া আছে কিনা
Future<bool> isBatteryUnrestricted() async {
  try {
    return (await _ch.invokeMethod<bool>('isIgnoringBattery')) ?? true;
  } catch (_) {
    return true;
  }
}

/// অ্যাপ বন্ধ থাকলেও কল/মেসেজ পেতে "ব্যাকগ্রাউন্ডে চালু রাখার" অনুমতি চায়।
/// প্রথমে বুঝিয়ে বলে, তারপর সিস্টেমের অনুমতির ডায়ালগ খোলে। না দিলে সর্বোচ্চ ৩ বার (প্রতিবার অ্যাপ খুললে) জিজ্ঞেস করে।
Future<void> askBatteryExemption(BuildContext context, {bool force = false}) async {
  if (await isBatteryUnrestricted()) return;
  final p = await SharedPreferences.getInstance();
  final asks = p.getInt('battery_asks') ?? 0;
  if (!force && asks >= 3) return;
  if (!context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.battery_charging_full, size: 36),
      title: m.Text(t('ব্যাকগ্রাউন্ডে চালু রাখুন', 'Allow background running')),
      content: m.Text(t(
          'অ্যাপ বন্ধ থাকলেও কল আর মেসেজ ঠিকমতো পেতে হলে পরের স্ক্রিনে "Allow" (অনুমতি দিন) চাপতে হবে। না দিলে ফোন অ্যাপটাকে ঘুম পাড়িয়ে দিতে পারে, তখন কল আসবে না।',
          'To receive calls and messages even when the app is closed, tap "Allow" on the next screen. Otherwise your phone may put the app to sleep and calls will not ring.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: m.Text(t('পরে', 'Later'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: m.Text(t('এগিয়ে যাও', 'Continue'))),
      ],
    ),
  );
  await p.setInt('battery_asks', asks + 1);
  if (ok == true) {
    try {
      await _ch.invokeMethod('requestIgnoreBattery');
    } catch (_) {}
  }
}
