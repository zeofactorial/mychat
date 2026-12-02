# MyChat v3 সেটআপ (ক্রম মেনে করো)

## ১. Supabase SQL (APK ইনস্টলের আগে)
SQL Editor-এ `supabase/update_v2.sql` চালানো না থাকলে আগে ওটা, তারপর `supabase/update_v3.sql` পেস্ট করে Run।

## ২. Edge Function বদলাও
Edge Functions -> swift-action -> কোড মুছে `supabase/swift-action.txt`-এর পুরো লেখা পেস্ট -> Deploy updates (শেষ লাইন `});` কি না দেখো)।

## ৩. রিকোয়েস্টের নোটিফিকেশনের জন্য নতুন Webhook (ঐচ্ছিক, কিন্তু দরকারি)
Database -> Webhooks -> Create a new hook:
- Name: notify_on_request, Table: chat_requests, Events: Insert + Update
- Type: Supabase Edge Functions, Function: swift-action
এটা না করলেও রিকোয়েস্ট নোটিফিকেশন মেনুতে (ঘণ্টা আইকন) আসবে, শুধু ফোনে পুশ আসবে না।

## ৪. Drive ব্যাকআপের এরর (sign_in_failed, 10) ঠিক করা
এই এরর মানে Google-এ অ্যাপের SHA-1 নিবন্ধিত নেই। কোডে সমস্যা নেই।
1. Firebase Console -> Project settings -> Your apps (Android) -> Add fingerprint -> SHA-1 বসাও:
   `B7:B8:8A:5F:0D:66:E2:45:FA:D2:97:0E:97:00:F8:BB:68:79:E5:A7`
2. Firebase -> Authentication -> Sign-in method -> Google -> Enable -> Save
3. Project settings থেকে নতুন `google-services.json` নামাও -> GitHub Secret `GOOGLE_SERVICES_JSON` বদলে দাও
4. console.cloud.google.com -> একই প্রজেক্ট -> APIs & Services -> Google Drive API -> Enable
5. OAuth consent screen -> Test users-এ তোমার Gmail যোগ করো
6. Build দাও। Actions লগে "Check Google sign-in config" ধাপে `SHA-1 ... True` আর `Web client ... True` দেখলে ঠিক আছে।

## ৫. Email OTP (সাইন আপে Gmail কোড)
- Gmail -> Security -> App passwords -> ১৬ অক্ষরের পাসওয়ার্ড বানাও
- Supabase -> Authentication -> Emails -> SMTP Settings -> Enable custom SMTP: smtp.gmail.com, Port 465, Username = তোমার Gmail, Password = App password, Sender = তোমার Gmail
- Authentication -> Sign In / Providers -> Email -> Confirm email অন
- Templates -> Confirm signup -> Body-তে `{{ .Token }}` থাকতে হবে

## ৬. GitHub
zip Extract করে ভেতরের সব ফাইল রিপোতে আপলোড (`.github`, `lib`, `android_res`, `signing`, `supabase`, `pubspec.yaml`)।
রিপো থেকে মুছে দিতে পারো: `native` ফোল্ডার আর রুটের `debug.keystore` (দুটোই অব্যবহৃত)।

## ৭. ফোন (Xiaomi/MIUI) - পপআপ নোটিফিকেশনের জন্য
Settings -> Notifications -> App notifications -> MyChat -> "Floating notifications" (Pop-up) চালু, "Lock screen" চালু।
Settings -> Apps -> MyChat -> Autostart চালু, Battery saver -> No restrictions।
