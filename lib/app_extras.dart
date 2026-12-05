import 'web_push.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:io';
import 'package:http/http.dart' as http;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import 'i18n.dart';
import 'main.dart';
import 'settings_page.dart' show mimeOf;
import 'user_profile_page.dart';
import 'mint_ui.dart';
import 'popup_banner.dart' show navKey;
import 'themes.dart';
import 'widgets.dart';

// ---------------- পোস্টে রিঅ্যাক্ট/কমেন্ট হলে মালিকের নোটিফিকেশন ----------------
// সারিটা থাকে প্রাপকের (to_user) নামে, তাই ব্যাকআপও প্রাপকেরই হয়
Future<void> notifyPost({required String toUser, required String kind, String? statusId, String? text}) async {
  if (toUser == myId) return;
  try {
    await supabase.from('post_notifs').insert({
      'to_user': toUser,
      'from_user': myId,
      'kind': kind,
      'status_id': statusId,
      'text': text,
    });
  } catch (_) {}
}

String notifText(Map r) {
  final tx = (r['text'] as String?) ?? '';
  switch (r['kind']) {
    case 'react':
      return t('তোমার পোস্টে $tx রিঅ্যাক্ট করেছে', 'reacted $tx to your post');
    case 'reply':
      return t('তোমার কমেন্টে রিপ্লাই দিয়েছে: $tx', 'replied to your comment: $tx');
    default:
      return t('তোমার পোস্টে কমেন্ট করেছে: $tx', 'commented on your post: $tx');
  }
}

// নোটিফিকেশন পেজের "অ্যাক্টিভিটি" ট্যাব
class ActivityList extends StatefulWidget {
  const ActivityList({super.key});
  @override
  State<ActivityList> createState() => _ActivityListState();
}

class _ActivityListState extends State<ActivityList> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await supabase
          .from('post_notifs')
          .select()
          .eq('to_user', myId)
          .order('created_at', ascending: false)
          .limit(100);
      if (mounted) {
        setState(() {
          _rows = [for (final r in rows) Map<String, dynamic>.from(r)];
          _loading = false;
        });
      }
      await supabase.from('post_notifs').update({'seen': true}).eq('to_user', myId).eq('seen', false);
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_rows.isEmpty) {
      return ListView(children: [
        Padding(padding: const EdgeInsets.all(32), child: Center(child: m.Text(t('কোনো অ্যাক্টিভিটি নেই', 'No activity yet')))),
      ]);
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(children: [
        for (final r in _rows)
          ListTile(
            leading: Avatar(nameOf(r['from_user'] as String), uid: r['from_user'] as String, profile: false),
            title: m.Text(nameOf(r['from_user'] as String),
                style: TextStyle(fontWeight: r['seen'] == true ? FontWeight.w500 : FontWeight.w800)),
            subtitle: m.Text(notifText(r), maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: m.Text(fmtShort(r['created_at']), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
            onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => r['status_id'] != null
                        ? PostViewPage(id: r['status_id'].toString())
                        : UserProfilePage(uid: r['from_user'] as String))),
          ),
      ]),
    );
  }
}

// ---------------- ভিডিও প্লেয়ার ----------------
bool isVideoName(String name) {
  final n = name.toLowerCase();
  return ['.mp4', '.mkv', '.mov', '.webm', '.3gp', '.avi', '.m4v'].any(n.endsWith);
}

class VideoPlayerPage extends StatefulWidget {
  final String url, title;
  const VideoPlayerPage({super.key, required this.url, required this.title});
  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage> {
  late final VideoPlayerController _c;
  bool _err = false;

  @override
  void initState() {
    super.initState();
    _c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _c.initialize().then((_) {
      if (mounted) {
        setState(() {});
        _c.play();
      }
    }).catchError((_) {
      if (mounted) setState(() => _err = true);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: m.Text(widget.title, maxLines: 1)),
      body: Center(
        child: _err
            ? m.Text(t('ভিডিও চালানো যায়নি', 'Could not play video'), style: const TextStyle(color: Colors.white))
            : !_c.value.isInitialized
                ? const CircularProgressIndicator()
                : Column(mainAxisSize: MainAxisSize.min, children: [
                    AspectRatio(aspectRatio: _c.value.aspectRatio, child: VideoPlayer(_c)),
                    VideoProgressIndicator(_c, allowScrubbing: true, padding: const EdgeInsets.all(14)),
                    ValueListenableBuilder<VideoPlayerValue>(
                      valueListenable: _c,
                      builder: (_, v, __) => IconButton(
                        iconSize: 58,
                        color: Colors.white,
                        icon: Icon(v.isPlaying ? Icons.pause_circle : Icons.play_circle),
                        onPressed: () => v.isPlaying ? _c.pause() : _c.play(),
                      ),
                    ),
                  ]),
      ),
    );
  }
}

// ---------------- APK শেয়ার ----------------
const _apkUrl = 'https://github.com/zeofactorial/mychat/releases/download/latest/app-arm64-v8a-release.apk';

String _mb(num b) => (b / 1048576).toStringAsFixed(1);

bool _validApk(File f) {
  try {
    if (!f.existsSync() || f.lengthSync() < 5 * 1024 * 1024) return false;
    final raf = f.openSync();
    final head = raf.readSync(4);
    raf.closeSync();
    return head.length == 4 && head[0] == 0x50 && head[1] == 0x4B; // "PK"
  } catch (_) {
    return false;
  }
}

/// APK শেয়ার: ১) ডাউনলোড লিংক (দ্রুত, বড় ফাইল পাঠানোর ঝামেলা নেই) ২) APK ফাইল (প্রগ্রেস সহ)
Future<void> shareApk(BuildContext context) async {
  final ctx = navKey.currentContext ?? context;
  final choice = await showModalBottomSheet<String>(
    context: ctx,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.link),
          title: m.Text(t('ডাউনলোড লিংক পাঠাও (প্রস্তাবিত)', 'Send download link (recommended)')),
          subtitle: m.Text(t('সাথে সাথে পাঠানো যায়, বড় ফাইল লাগে না', 'Instant, no big file to send')),
          onTap: () => Navigator.pop(c, 'link'),
        ),
        ListTile(
          leading: const Icon(Icons.android),
          title: m.Text(t('APK ফাইল পাঠাও', 'Send APK file')),
          subtitle: m.Text(t('ডাউনলোড হয়ে তারপর শেয়ার হবে', 'Downloads first, then shares')),
          onTap: () => Navigator.pop(c, 'file'),
        ),
      ]),
    ),
  );
  if (choice == null) return;
  if (choice == 'link') {
    await Share.share('MyChat ডাউনলোড করো (APK):\n$_apkUrl');
    return;
  }
  await _shareApkFile(navKey.currentContext ?? ctx);
}

Future<void> _shareApkFile(BuildContext ctx) async {
  final status = ValueNotifier<String>(t('শুরু হচ্ছে...', 'Starting...'));
  final prog = ValueNotifier<double?>(null);
  var cancelled = false, dialogOpen = true;
  showDialog(
    context: ctx,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      title: m.Text(t('APK তৈরি হচ্ছে', 'Preparing APK')),
      content: ValueListenableBuilder<String>(
        valueListenable: status,
        builder: (_, s, __) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          ValueListenableBuilder<double?>(
              valueListenable: prog, builder: (_, p, __) => LinearProgressIndicator(value: p)),
          const SizedBox(height: 12),
          m.Text(s),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () {
              cancelled = true;
              dialogOpen = false;
              Navigator.pop(c);
            },
            child: m.Text(t('বাতিল', 'Cancel'))),
      ],
    ),
  );
  void closeDialog() {
    if (dialogOpen && ctx.mounted) {
      dialogOpen = false;
      Navigator.of(ctx, rootNavigator: true).pop();
    }
  }

  void fail(String e) {
    closeDialog();
    if (ctx.mounted) {
      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: m.Text(t('APK শেয়ার করা যায়নি: $e', 'Could not share APK: $e'))));
    }
  }

  try {
    final dir = await getTemporaryDirectory();
    final dst = '${dir.path}/MyChat.apk';
    final f = File(dst);
    if (f.existsSync()) f.deleteSync();
    var ok = false;

    // ১) GitHub Release থেকে CI-তে বানানো APK
    status.value = t('GitHub থেকে খোঁজা হচ্ছে...', 'Checking GitHub...');
    final client = http.Client();
    try {
      final resp = await client.send(http.Request('GET', Uri.parse(_apkUrl))).timeout(const Duration(seconds: 20));
      if (resp.statusCode == 200) {
        final total = resp.contentLength ?? 0;
        final sink = f.openWrite();
        var got = 0;
        try {
          await for (final chunk in resp.stream.timeout(const Duration(seconds: 25))) {
            if (cancelled) break;
            sink.add(chunk);
            got += chunk.length;
            status.value = t('ডাউনলোড: ${_mb(got)} / ${_mb(total)} MB', 'Downloading: ${_mb(got)} / ${_mb(total)} MB');
            prog.value = total > 0 ? got / total : null;
          }
        } finally {
          await sink.close();
        }
        ok = !cancelled && _validApk(f) && (total == 0 || f.lengthSync() == total);
      } else {
        status.value = t('GitHub-এ APK পাওয়া যায়নি (${resp.statusCode}), ফোনের APK নেওয়া হচ্ছে...',
            'APK not on GitHub (${resp.statusCode}), using installed APK...');
      }
    } catch (_) {
      status.value = t('ডাউনলোড হয়নি, ফোনের APK নেওয়া হচ্ছে...', 'Download failed, using installed APK...');
    } finally {
      client.close();
    }
    if (cancelled) return;

    // ২) না পারলে ফোনে ইনস্টল থাকা APK-র কপি
    if (!ok) {
      prog.value = null;
      String? src;
      try {
        src = await const MethodChannel('mychat/app').invokeMethod<String>('apkPath');
      } catch (_) {}
      if (src == null) {
        final maps = await File('/proc/self/maps').readAsString();
        src = RegExp(r'(/data/app/[^\s]*?base\.apk)').firstMatch(maps)?.group(1);
      }
      if (src == null) throw 'APK file not found';
      status.value = t('কপি হচ্ছে (${_mb(File(src).lengthSync())} MB)...', 'Copying (${_mb(File(src).lengthSync())} MB)...');
      await File(src).copy(dst);
      ok = _validApk(f);
    }
    if (!ok) throw t('APK ফাইল ঠিক নেই', 'APK file is not valid');

    status.value = t('শেয়ার খোলা হচ্ছে...', 'Opening share...');
    final size = _mb(f.lengthSync());
    closeDialog();
    await Share.shareXFiles([XFile(dst, mimeType: 'application/vnd.android.package-archive', name: 'MyChat.apk')],
        text: 'MyChat ($size MB)');
  } catch (e) {
    fail('$e');
  }
}

// ---------------- হ্যামবার্গার মেনু ----------------
class AppDrawer extends StatelessWidget {
  final VoidCallback onSettings;
  const AppDrawer({super.key, required this.onSettings});

  Widget _item(BuildContext context, IconData icon, String label, VoidCallback onTap) {
    final c = curColor.c1;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 2),
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(color: c.withAlpha(30), borderRadius: BorderRadius.circular(14)),
        child: Icon(icon, color: c),
      ),
      title: m.Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
      trailing: const Icon(Icons.chevron_right),
      onTap: () {
        Navigator.pop(context);
        onTap();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = curColor;
    return Drawer(
      child: Stack(children: [
        const Positioned.fill(child: MintBg()),
        SafeArea(
          child: Column(children: [
            InkWell(
              borderRadius: BorderRadius.circular(28),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(context, MaterialPageRoute(builder: (_) => UserProfilePage(uid: myId)));
              },
              child: Container(
                margin: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [a.c2.withAlpha(90), a.c1.withAlpha(40)]),
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Row(children: [
                  Avatar(nameOf(myId), uid: myId, radius: 28, profile: false),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      m.Text(nameOf(myId),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19)),
                      m.Text('${t('আমার প্রোফাইল', 'My profile')}  ›'),
                    ]),
                  ),
                ]),
              ),
            ),
            if (!kIsWeb) _item(context, Icons.send_rounded, t('APK ফাইল শেয়ার করো', 'Share APK file'), () => shareApk(context)),
            if (kIsWeb) _item(context, Icons.notifications_active_outlined, t('নোটিফিকেশন চালু করো', 'Enable notifications'), () => enableWebPush(context)),
            _item(context, Icons.settings_rounded, t('সেটিংস', 'Settings'), onSettings),
            _item(context, Icons.info_outline_rounded, t('MyChat সম্পর্কে', 'About MyChat'),
                () => showAboutDialog(context: context, applicationName: 'MyChat', applicationVersion: '2.0.0')),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 26),
              child: Row(children: [
                Icon(Icons.eco_rounded, size: 52, color: a.c1),
                const SizedBox(width: 12),
                Expanded(
                    child: m.Text(t('MyChat-এর সাথে যুক্ত থাকো ♡', 'Stay connected with MyChat ♡'),
                        style: TextStyle(color: a.c1, fontWeight: FontWeight.w600))),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}

// ---------------- অন্য অ্যাপ থেকে শেয়ার করা কনটেন্ট MyChat-এ পাঠানো ----------------
class ShareTargetPage extends StatefulWidget {
  final List<SharedMediaFile> items;
  const ShareTargetPage({super.key, required this.items});
  @override
  State<ShareTargetPage> createState() => _ShareTargetPageState();
}

class _ShareTargetPageState extends State<ShareTargetPage> {
  List<Map<String, dynamic>> _convs = [];
  final Set<String> _sel = {};
  bool _loading = true, _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await loadProfiles();
      final rows = await supabase.rpc('my_conversations') as List;
      if (mounted) {
        setState(() {
          _convs = [for (final r in rows) Map<String, dynamic>.from(r as Map)];
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _nm(Map cv) => cv['is_group'] == true ? ((cv['name'] as String?) ?? '') : nameOf(cv['other_id'] as String?);

  void _snack(String s) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: m.Text(s)));
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    try {
      final msgs = <Map<String, dynamic>>[];
      for (final it in widget.items) {
        if (it.type == SharedMediaType.text || it.type == SharedMediaType.url) {
          msgs.add({'content': it.path, 'kind': 'text'});
          continue;
        }
        final bytes = await File(it.path).readAsBytes();
        if (bytes.length > 25 * 1024 * 1024) {
          _snack(t('ফাইল ২৫ MB-এর বেশি হতে পারবে না', 'File must be under 25 MB'));
          continue;
        }
        final name = it.path.split('/').last;
        var ext = name.contains('.') ? name.split('.').last.toLowerCase() : 'bin';
        if (!RegExp(r'^[a-z0-9]{1,8}$').hasMatch(ext)) ext = 'bin';
        final path = '$myId/${DateTime.now().millisecondsSinceEpoch}_${msgs.length}.$ext';
        await supabase.storage
            .from('chat-media')
            .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mimeOf(ext)));
        final img = it.type == SharedMediaType.image;
        msgs.add({
          'content': img ? t('🖼 ছবি', '🖼 Photo') : '📎 $name',
          'kind': img ? 'image' : 'file',
          'media_path': path,
          'media_name': name,
          'media_size': bytes.length,
        });
      }
      for (final id in _sel) {
        final raw = _convs.firstWhere((c) => c['id'].toString() == id)['id'];
        for (final mm in msgs) {
          await supabase
              .from('messages')
              .insert({'conversation_id': raw, 'user_id': myId, 'username': myName, ...mm});
        }
      }
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: m.Text(t('পাঠানো হয়েছে', 'Sent'))));
      return;
    } catch (e) {
      _snack(t('পাঠানো যায়নি: $e', 'Could not send: $e'));
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final texts = widget.items.where((i) => i.type == SharedMediaType.text || i.type == SharedMediaType.url);
    final files = widget.items.length - texts.length;
    return Scaffold(
      appBar: AppBar(title: m.Text(t('MyChat-এ পাঠাও', 'Send via MyChat'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: m.Text(
                [if (files > 0) t('${files}টা ফাইল', '$files file(s)'), if (texts.isNotEmpty) texts.first.path].join(' • '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Theme.of(context).hintColor)),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(children: [
                  for (final cv in _convs)
                    CheckboxListTile(
                      value: _sel.contains(cv['id'].toString()),
                      onChanged: (v) => setState(() => v == true ? _sel.add(cv['id'].toString()) : _sel.remove(cv['id'].toString())),
                      secondary: Avatar(_nm(cv),
                          uid: cv['is_group'] == true ? null : cv['other_id'] as String?,
                          gid: cv['is_group'] == true ? cv['id'].toString() : null,
                          group: cv['is_group'] == true,
                          profile: false,
                          radius: 20),
                      title: m.Text(_nm(cv)),
                    ),
                ]),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: (_sel.isEmpty || _sending) ? null : _send,
            icon: _sending
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.send),
            label: m.Text('${t('পাঠাও', 'Send')} (${_sel.length})'),
          ),
        ),
      ),
    );
  }
}
