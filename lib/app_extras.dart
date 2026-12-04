import 'dart:io';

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
Future<void> shareApk(BuildContext context) async {
  final msg = ScaffoldMessenger.of(context);
  try {
    String? src;
    try {
      src = await const MethodChannel('mychat/app').invokeMethod<String>('apkPath');
    } catch (_) {}
    if (src == null) {
      final maps = await File('/proc/self/maps').readAsString();
      src = RegExp(r'(/data/app/[^\s]*?base\.apk)').firstMatch(maps)?.group(1);
    }
    if (src == null) throw 'APK file not found';
    final dir = await getTemporaryDirectory();
    final dst = '${dir.path}/MyChat.apk';
    await File(src).copy(dst);
    await Share.shareXFiles([XFile(dst, mimeType: 'application/vnd.android.package-archive', name: 'MyChat.apk')],
        text: 'MyChat');
  } catch (e) {
    msg.showSnackBar(SnackBar(content: m.Text(t('APK শেয়ার করা যায়নি: $e', 'Could not share APK: $e'))));
  }
}

// ---------------- হ্যামবার্গার মেনু ----------------
class AppDrawer extends StatelessWidget {
  final VoidCallback onSettings;
  const AppDrawer({super.key, required this.onSettings});

  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: SafeArea(
        child: ListView(children: [
          ListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            leading: Avatar(nameOf(myId), uid: myId, radius: 26, profile: false),
            title: m.Text(nameOf(myId), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            subtitle: m.Text(t('আমার প্রোফাইল', 'My profile')),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(context, MaterialPageRoute(builder: (_) => UserProfilePage(uid: myId)));
            },
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.android),
            title: m.Text(t('APK ফাইল শেয়ার করো', 'Share APK file')),
            onTap: () {
              Navigator.pop(context);
              shareApk(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: m.Text(t('সেটিংস', 'Settings')),
            onTap: () {
              Navigator.pop(context);
              onSettings();
            },
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: m.Text(t('MyChat সম্পর্কে', 'About MyChat')),
            onTap: () {
              Navigator.pop(context);
              showAboutDialog(context: context, applicationName: 'MyChat', applicationVersion: '2.0.0');
            },
          ),
        ]),
      ),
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
