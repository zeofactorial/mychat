import 'local_cache.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'web_util.dart';
import 'app_extras.dart' show isVideoName, VideoPlayerPage;
import 'chat_media.dart';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'call_service.dart';
import 'chat_themes.dart';
import 'themes.dart' show curColor;
import 'group_profile.dart';
import 'user_profile_page.dart';
import 'package:url_launcher/url_launcher.dart';

import 'i18n.dart';
import 'main.dart';
import 'settings_page.dart' show mimeOf;
import 'ui_tabs.dart';
import 'widgets.dart';

final Map<String, Future<String>> _urlCache = {};

Future<String> signedUrl(String path) => _urlCache.putIfAbsent(
    path, () => supabase.storage.from('chat-media').createSignedUrl(path, 60 * 60 * 6));

String fmtSize(dynamic bytes) {
  final b = (bytes as num?)?.toDouble() ?? 0;
  if (b < 1024) return '${b.toInt()} B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
  return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
}

String mmss(int secs) => '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';

String timeOf(dynamic iso) {
  if (iso == null) return '';
  final d = DateTime.parse(iso.toString()).toLocal();
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';
}

String dayLabel(DateTime d) {
  final n = DateTime.now();
  final a = DateTime(d.year, d.month, d.day);
  final b = DateTime(n.year, n.month, n.day);
  final diff = b.difference(a).inDays;
  if (diff == 0) return t('আজ', 'Today');
  if (diff == 1) return t('গতকাল', 'Yesterday');
  return '${moName(d.month - 1)} ${d.day}, ${d.year}';
}

const _reactions = ['❤️', '👍', '😂', '😮', '😢', '🙏'];
const _emojis = [
  '😀', '😁', '😂', '🤣', '😊', '😍', '😘', '😎', '🤔', '😢', '😭', '😡',
  '👍', '👎', '👏', '🙏', '💪', '🔥', '❤️', '💔', '🎉', '✨', '🌹', '👌',
  '😮', '😴', '🤗', '😇', '🥰', '😅', '🙄', '😉', '🤝', '🙌', '💯', '✅',
];

class ChatPage extends StatefulWidget {
  final String conversationId;
  final String title;
  final bool isGroup;
  final String? otherId;

  const ChatPage({
    super.key,
    required this.conversationId,
    required this.title,
    required this.isGroup,
    this.otherId,
  });

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _controller = TextEditingController();
  late final Stream<List<Map<String, dynamic>>> _stream;
  Map<String, dynamic>? _editing;
  List<String> _memberIds = [];
  bool _hasText = false;
  final List<_Pending> _pending = []; // পাঠানোর অপেক্ষায় থাকা ছবি/ভিডিও/ফাইল
  bool _uploading = false;
  bool _recording = false;
  int _recSecs = 0;
  Timer? _recTimer;
  final _rec = AudioRecorder();
  int _lastUnreadMarked = -1;
  int? _wpShared; // দুজনের জন্য শেয়ারড থিম
  Timer? _wpTimer;
  List<Map<String, dynamic>>? _cachedMsgs; // ফোনে জমা মেসেজ: স্ক্রিন খোলামাত্র দেখায়
  String _lastSaved = '';

  String get _cacheKey => 'msgs_${supabase.auth.currentUser?.id}_${widget.conversationId}';

  Future<void> _loadCachedMsgs() async {
    final c = await LocalCache.read(_cacheKey);
    if (c is List && mounted && _cachedMsgs == null) {
      setState(() => _cachedMsgs = c.map((e) => Map<String, dynamic>.from(e as Map)).toList());
    }
  }

  void _saveMsgs(List<Map<String, dynamic>> msgs) {
    final sig = '${msgs.length}|${msgs.isEmpty ? '' : '${msgs.first['id']}${msgs.first['content']}${msgs.first['deleted']}'}';
    if (sig == _lastSaved) return;
    _lastSaved = sig;
    LocalCache.write(_cacheKey, msgs);
  }

  @override
  void initState() {
    super.initState();
    _loadCachedMsgs();
    openConversationId = widget.conversationId;
    _stream = supabase
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', widget.conversationId)
        .order('created_at', ascending: false)
        .limit(200);
    _controller.addListener(() {
      final h = _controller.text.trim().isNotEmpty;
      if (h != _hasText) setState(() => _hasText = h);
    });
    _loadMeta();
    _loadTheme();
    _wpTimer = Timer.periodic(const Duration(seconds: 4), (_) => _loadTheme());
  }

  Future<void> _loadTheme() async {
    try {
      final v = await supabase.rpc('get_chat_theme', params: {'cid': widget.conversationId.toString()});
      final n = v is int ? v : null;
      if (n != _wpShared && mounted) setState(() => _wpShared = n);
    } catch (_) {}
  }

  Future<void> _loadMeta() async {
    try {
      if (widget.isGroup) {
        final rows = await supabase
            .from('conversation_members')
            .select('user_id')
            .eq('conversation_id', widget.conversationId);
        _memberIds = [for (final r in rows) r['user_id'] as String];
      } else if (widget.otherId != null) {
        final p = await supabase
            .from('profiles')
            .select('id,username,last_seen,sound,avatar_url,shape')
            .eq('id', widget.otherId!)
            .single();
        profiles[widget.otherId!] = {...?profiles[widget.otherId!], ...Map<String, dynamic>.from(p)};
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  @override
  void dispose() {
    if (openConversationId == widget.conversationId) openConversationId = null;
    markConvSeen(widget.conversationId.toString(), force: true);
    _wpTimer?.cancel();
    _recTimer?.cancel();
    _rec.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: m.Text(s)));
  }

  // পড়া হয়েছে চিহ্ন (রিড রিসিপ্ট চালু থাকলে)
  void _markRead(List<Map<String, dynamic>> msgs) {
    markConvSeen(widget.conversationId.toString());
    if (!privRead.value) return;
    final unread = msgs.where((x) => x['user_id'] != myId && x['read_at'] == null).length;
    if (unread == 0 || unread == _lastUnreadMarked) return;
    _lastUnreadMarked = unread;
    supabase.rpc('mark_read', params: {'cid': widget.conversationId}).then((_) {}).catchError((_) {});
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty && _pending.isEmpty) return;
    if (_pending.isNotEmpty && _editing == null) {
      final list = List<_Pending>.of(_pending);
      setState(() => _pending.clear());
      for (final p in list) {
        await _sendMedia(kind: p.kind, bytes: p.bytes, name: p.name, ext: p.ext);
      }
      if (text.isEmpty) return;
    }
    if (text.isEmpty) return;
    final editing = _editing;
    _controller.clear();
    setState(() => _editing = null);
    try {
      if (editing != null) {
        await supabase.from('messages').update({
          'content': text,
          'edited_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', editing['id']);
      } else {
        await supabase.from('messages').insert({
          'conversation_id': widget.conversationId,
          'user_id': myId,
          'username': myName,
          'content': text,
        });
      }
    } catch (e) {
      _snack(t('মেসেজ যায়নি: $e', 'Message not sent: $e'));
    }
  }

  Future<void> _sendMedia({
    required String kind,
    required Uint8List bytes,
    required String name,
    required String ext,
    int? durationMs,
  }) async {
    setState(() => _uploading = true);
    try {
      final path = '$myId/${DateTime.now().millisecondsSinceEpoch}.$ext';
      await supabase.storage.from('chat-media').uploadBinary(path, bytes,
          fileOptions: FileOptions(contentType: mimeOf(ext)));
      final label = kind == 'image'
          ? t('🖼 ছবি', '🖼 Photo')
          : kind == 'voice'
              ? t('🎤 ভয়েস মেসেজ', '🎤 Voice message')
              : '📎 $name';
      await supabase.from('messages').insert({
        'conversation_id': widget.conversationId,
        'user_id': myId,
        'username': myName,
        'content': label,
        'kind': kind,
        'media_path': path,
        'media_name': name,
        'media_size': bytes.length,
        'duration_ms': durationMs,
      });
    } catch (e) {
      _snack(t('পাঠানো যায়নি: $e', 'Could not send: $e'));
    }
    if (mounted) setState(() => _uploading = false);
  }

  Future<void> _pick(FileType type, String kind) async {
    try {
      // গ্যালারি থেকে একসাথে অনেক ছবি বাছা যাবে
      final res = await FilePicker.platform.pickFiles(type: type, withData: true, allowMultiple: type == FileType.image);
      if (res == null || res.files.isEmpty) return;
      var files = res.files;
      if (files.length > 10) {
        files = files.take(10).toList();
        _snack(t('একসাথে সর্বোচ্চ ১০টা পাঠানো যাবে', 'You can send up to 10 at once'));
      }
      for (final f in files) {
        final bytes = f.bytes;
        if (bytes == null) continue;
        if (bytes.length > 25 * 1024 * 1024) {
          _snack(t('ফাইল ২৫ MB-এর বেশি হতে পারবে না', 'File must be under 25 MB'));
          continue;
        }
        var ext = (f.extension ?? 'bin').toLowerCase();
        if (!RegExp(r'^[a-z0-9]{1,8}$').hasMatch(ext)) ext = 'bin';
        if (_pending.length >= 10) {
          _snack(t('একসাথে সর্বোচ্চ ১০টা পাঠানো যাবে', 'You can send up to 10 at once'));
          break;
        }
        if (mounted) setState(() => _pending.add(_Pending(kind, bytes, f.name, ext)));
      }
    } catch (e) {
      _snack(t('ফাইল বাছাই করা যায়নি: $e', 'Could not pick file: $e'));
    }
  }

  void _attachSheet() {
    Widget item(IconData icon, Color color, String label, VoidCallback onTap) => InkWell(
          onTap: () {
            Navigator.pop(context);
            onTap();
          },
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              CircleAvatar(radius: 28, backgroundColor: color, child: Icon(icon, color: Colors.white)),
              const SizedBox(height: 6),
              m.Text(label),
            ]),
          ),
        );
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            item(Icons.photo_library, const Color(0xFF16A34A), t('ছবি', 'Photo'),
                () => _pick(FileType.image, 'image')),
            item(Icons.videocam, const Color(0xFF2563EB), t('ভিডিও', 'Video'),
                () => _pick(FileType.video, 'file')),
            item(Icons.insert_drive_file, const Color(0xFFEA580C), t('ফাইল', 'File'),
                () => _pick(FileType.any, 'file')),
          ]),
        ),
      ),
    );
  }

  void _emojiSheet() {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(spacing: 4, runSpacing: 4, children: [
            for (final e in _emojis)
              InkWell(
                onTap: () {
                  _controller.text += e;
                  _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
                  Navigator.pop(context);
                },
                child: Padding(padding: const EdgeInsets.all(8), child: m.Text(e, style: const TextStyle(fontSize: 26))),
              ),
          ]),
        ),
      ),
    );
  }

  Future<void> _startRec() async {
    try {
      if (!await _rec.hasPermission()) {
        _snack(t('মাইক্রোফোনের অনুমতি দাও', 'Allow microphone permission'));
        return;
      }
      final path = await recPath('v');
      await _rec.start(recConfig(), path: path);
      _recSecs = 0;
      _recTimer?.cancel();
      _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _recSecs++);
      });
      setState(() => _recording = true);
    } catch (e) {
      _snack(t('রেকর্ড শুরু হয়নি: $e', 'Could not start recording: $e'));
    }
  }

  Future<void> _stopRec(bool send) async {
    _recTimer?.cancel();
    final secs = _recSecs;
    setState(() => _recording = false);
    try {
      final path = await _rec.stop();
      if (!send || path == null || secs < 1) return;
      final bytes = await recBytes(path);
      await _sendMedia(kind: 'voice', bytes: bytes, name: 'voice.$recExt', ext: recExt, durationMs: secs * 1000);
    } catch (e) {
      _snack(t('ভয়েস পাঠানো যায়নি: $e', 'Could not send voice: $e'));
    }
  }

  Future<void> _delete(Map<String, dynamic> msg) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: m.Text(t('মেসেজ মুছবে?', 'Delete message?')),
        content: m.Text(t('এটা সবার কাছ থেকেই মুছে যাবে।', 'It will be deleted for everyone.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: m.Text(t('না', 'No'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: m.Text(t('মুছো', 'Delete'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await supabase.from('messages').update({'deleted': true, 'content': ''}).eq('id', msg['id']);
    } catch (e) {
      _snack(t('মোছা যায়নি: $e', "Couldn't delete: $e"));
    }
  }

  Future<void> _react(Map<String, dynamic> msg, String emoji) async {
    try {
      await supabase.rpc('react_message', params: {'mid': msg['id'].toString(), 'emoji': emoji});
    } catch (e) {
      _snack(t('রিঅ্যাকশন যায়নি: $e', 'Reaction failed: $e'));
    }
  }

  // লং প্রেস: ইমোজি রিঅ্যাকশন + অ্যাকশন
  void _actions(Map<String, dynamic> msg) {
    if (msg['deleted'] == true) return;
    final mine = msg['user_id'] == myId;
    final isText = (msg['kind'] ?? 'text') == 'text';
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: softPrimary(context), borderRadius: BorderRadius.circular(30)),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                for (final e in _reactions)
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () {
                      Navigator.pop(context);
                      _react(msg, e);
                    },
                    child: Padding(padding: const EdgeInsets.all(6), child: m.Text(e, style: const TextStyle(fontSize: 28))),
                  ),
              ]),
            ),
          ),
          if (msg['media_path'] != null && (msg['kind'] ?? 'text') != 'text')
            ListTile(
              leading: const Icon(Icons.download),
              title: m.Text(t('ডাউনলোড', 'Download')),
              onTap: () async {
                Navigator.pop(context);
                try {
                  final u = await signedUrl(msg['media_path'].toString());
                  if (mounted) {
                    await downloadMedia(context, u,
                        (msg['media_name'] ?? msg['media_path'].toString().split('/').last).toString());
                  }
                } catch (e) {
                  _snack('$e');
                }
              },
            ),
          ListTile(
            leading: const Icon(Icons.forward),
            title: m.Text(t('ফরওয়ার্ড', 'Forward')),
            onTap: () {
              Navigator.pop(context);
              _forward(msg);
            },
          ),
          if (isText)
            ListTile(
              leading: const Icon(Icons.copy),
              title: m.Text(t('কপি', 'Copy')),
              onTap: () {
                Navigator.pop(context);
                Clipboard.setData(ClipboardData(text: msg['content'] ?? ''));
                _snack(t('কপি হয়েছে', 'Copied'));
              },
            ),
          if (mine && isText)
            ListTile(
              leading: const Icon(Icons.edit),
              title: m.Text(t('এডিট', 'Edit')),
              onTap: () {
                Navigator.pop(context);
                setState(() => _editing = msg);
                _controller.text = msg['content'] ?? '';
              },
            ),
          if (mine)
            ListTile(
              leading: const Icon(Icons.delete, color: Colors.red),
              title: m.Text(t('সবার জন্য মুছো', 'Delete for everyone')),
              onTap: () {
                Navigator.pop(context);
                _delete(msg);
              },
            ),
        ]),
      ),
    );
  }

  Future<void> _addMembers() async {
    final cands = profiles.values.where((p) => !_memberIds.contains(p['id'])).toList();
    final sel = <String>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: m.Text(t('মেম্বার যোগ করো', 'Add members')),
          content: SizedBox(
            width: double.maxFinite,
            child: cands.isEmpty
                ? m.Text(t('যোগ করার মতো কেউ নেই', 'No one left to add'))
                : ListView(shrinkWrap: true, children: [
                    for (final p in cands)
                      CheckboxListTile(
                        value: sel.contains(p['id']),
                        onChanged: (v) => set(() {
                          if (v == true) {
                            sel.add(p['id'] as String);
                          } else {
                            sel.remove(p['id']);
                          }
                        }),
                        secondary: Avatar(nameOf(p['id'] as String), uid: p['id'] as String, radius: 18),
                        title: m.Text(nameOf(p['id'] as String)),
                      ),
                  ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: m.Text(t('বাতিল', 'Cancel'))),
            FilledButton(
              onPressed: sel.isEmpty ? null : () => Navigator.pop(c, true),
              child: m.Text(t('যোগ করো', 'Add')),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await supabase.rpc('add_group_members',
          params: {'cid': widget.conversationId.toString(), 'uids': sel.toList()});
      await _loadMeta();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: m.Text(t('মেম্বার যোগ হয়েছে', 'Members added'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: m.Text(t('যোগ করা যায়নি: $e', 'Could not add: $e'))));
      }
    }
  }

  void _call(bool video) {
    if (widget.isGroup || widget.otherId == null) {
      _snack(t('গ্রুপে কল এখনো নেই', 'Group calls are not available yet'));
      return;
    }
    CallService.I.startCall(
        peerId: widget.otherId!,
        peerName: widget.title,
        video: video,
        convId: widget.conversationId.toString());
  }

  void _openProfile() {
    if (widget.isGroup) {
      Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => GroupProfilePage(
                  gid: widget.conversationId.toString(), title: widget.title, memberIds: _memberIds)));
    } else if (widget.otherId != null) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => UserProfilePage(uid: widget.otherId!)));
    }
  }

  Future<void> _forward(Map<String, dynamic> msg) async {
    final pick = await pickConversation(context);
    if (pick == null) return;
    try {
      await supabase.from('messages').insert({
        'conversation_id': pick['id'],
        'user_id': myId,
        'username': myName,
        'content': msg['content'],
        'kind': msg['kind'] ?? 'text',
        if (msg['media_path'] != null) 'media_path': msg['media_path'],
        if (msg['media_name'] != null) 'media_name': msg['media_name'],
        if (msg['media_size'] != null) 'media_size': msg['media_size'],
        if (msg['duration_ms'] != null) 'duration_ms': msg['duration_ms'],
      });
      _snack(t('ফরওয়ার্ড হয়েছে', 'Forwarded'));
    } catch (e) {
      _snack(t('ফরওয়ার্ড হয়নি: $e', 'Forward failed: $e'));
    }
  }

  ChatThemeDef? get _th => chatThemeOf(_wpShared ?? wallpaperIdx.value);

  Widget _themed(Widget child) {
    final th = _th;
    if (th == null) return child;
    final b = th.dark ? Brightness.dark : Brightness.light;
    final base = Theme.of(context);
    return Theme(
        data: base.copyWith(
            brightness: b,
            colorScheme: base.colorScheme.copyWith(brightness: b, primary: th.accent, onSurface: th.fg)),
        child: child);
  }

  Widget _backdrop(Widget child) {
    final th = _th;
    if (th == null) return child;
    return Stack(children: [Positioned.fill(child: ThemeBackdrop(th)), child]);
  }

  void _showMembers() {
    if (!widget.isGroup) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: m.Text(widget.title),
        content: SizedBox(
          width: double.maxFinite,
          child: ValueListenableBuilder<Set<String>>(
            valueListenable: onlineUsers,
            builder: (context, on, _) => ListView(shrinkWrap: true, children: [
              for (final id in _memberIds)
                ListTile(
                  leading: Avatar(nameOf(id), uid: id, radius: 18, online: on.contains(id)),
                  title: m.Text(id == myId ? '${nameOf(id)} (${t('আমি', 'me')})' : nameOf(id)),
                  subtitle: m.Text(on.contains(id)
                      ? t('অনলাইন', 'Online')
                      : '${t('শেষ দেখা', 'Last seen')}: ${fmtFull(profiles[id]?['last_seen'])}'),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _status() {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: onlineUsers,
      builder: (context, on, _) {
        final hint = TextStyle(fontSize: 12, color: Theme.of(context).hintColor);
        if (widget.isGroup) {
          final cnt = _memberIds.where(on.contains).length;
          return m.Text(
              t('${_memberIds.length} জন মেম্বার · $cnt জন অনলাইন', '${_memberIds.length} members · $cnt online'),
              style: hint);
        }
        if (on.contains(widget.otherId)) {
          return m.Text(t('অনলাইন', 'Online'),
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.primary));
        }
        final ls = profiles[widget.otherId]?['last_seen'];
        return m.Text(ls == null ? '' : '${t('শেষ দেখা', 'Last seen')}: ${fmtShort(ls)}', style: hint);
      },
    );
  }

  Widget _inputBar(BuildContext context) {
    final primary = _th?.accent ?? Theme.of(context).colorScheme.primary;
    if (_recording) {
      return Row(children: [
        IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () => _stopRec(false)),
        const Icon(Icons.fiber_manual_record, color: Colors.red, size: 14),
        const SizedBox(width: 6),
        m.Text(mmss(_recSecs), style: const TextStyle(fontSize: 16)),
        const Spacer(),
        m.Text(t('রেকর্ড হচ্ছে...', 'Recording...')),
        const SizedBox(width: 8),
        IconButton.filled(icon: const Icon(Icons.send), onPressed: () => _stopRec(true)),
      ]);
    }
    final bar = Row(children: [
      if (_uploading)
        const Padding(
          padding: EdgeInsets.all(12),
          child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
        )
      else if (!_hasText && _editing == null) ...[
        IconButton(
          tooltip: t('ছবি', 'Photo'),
          icon: const Icon(Icons.image_outlined),
          onPressed: () => _pick(FileType.image, 'image'),
        ),
        IconButton(
          tooltip: t('ভিডিও', 'Video'),
          icon: const Icon(Icons.videocam_outlined),
          onPressed: () => _pick(FileType.video, 'file'),
        ),
        IconButton(
          tooltip: t('ফাইল', 'File'),
          icon: const Icon(Icons.attach_file),
          onPressed: () => _pick(FileType.any, 'file'),
        ),
      ],
      Expanded(
        child: Container(
          padding: const EdgeInsets.only(left: 16, right: 4),
          decoration: BoxDecoration(
              color: _th?.field ?? (Theme.of(context).brightness == Brightness.dark ? const Color(0xFF232540) : const Color(0xFFF1F2F6)),
              borderRadius: BorderRadius.circular(28)),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _controller,
                minLines: 1,
                maxLines: 5,
                decoration: InputDecoration(
                  hintText: t('মেসেজ লেখো...', 'Type a message...'),
                  border: InputBorder.none,
                ),
              ),
            ),
            IconButton(icon: const Icon(Icons.emoji_emotions_outlined), onPressed: _emojiSheet),
          ]),
        ),
      ),
      const SizedBox(width: 8),
      CircleAvatar(
        radius: 24,
        backgroundColor: primary,
        child: (_hasText || _editing != null || _pending.isNotEmpty)
            ? IconButton(
                onPressed: _send,
                icon: Icon(_editing != null ? Icons.check : Icons.send, color: Colors.white))
            : IconButton(
                onPressed: _uploading ? null : _startRec,
                icon: const Icon(Icons.mic, color: Colors.white)),
      ),
    ]);
    if (_pending.isEmpty) return bar;
    return Column(mainAxisSize: MainAxisSize.min, children: [_pendingStrip(), bar]);
  }

  Widget _pendingStrip() => SizedBox(
        height: 84,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(4, 6, 4, 6), children: [
          for (var i = 0; i < _pending.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Stack(clipBehavior: Clip.none, children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 70,
                    height: 70,
                    child: _pending[i].kind == 'image'
                        ? Image.memory(_pending[i].bytes, fit: BoxFit.cover)
                        : Container(
                            color: Theme.of(context).colorScheme.primary.withAlpha(40),
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Icon(isVideoName(_pending[i].name) ? Icons.play_circle_fill : Icons.insert_drive_file, size: 28),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: m.Text(_pending[i].name,
                                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10)),
                              ),
                            ]),
                          ),
                  ),
                ),
                Positioned(
                  top: -6,
                  right: -6,
                  child: GestureDetector(
                    onTap: () => setState(() => _pending.removeAt(i)),
                    child: const CircleAvatar(
                        radius: 10, backgroundColor: Colors.black54, child: Icon(Icons.close, size: 12, color: Colors.white)),
                  ),
                ),
              ]),
            ),
        ]),
      );

  List<Widget> _items(List<Map<String, dynamic>> msgs) {
    final out = <Widget>[];
    for (var i = 0; i < msgs.length; i++) {
      final msg = msgs[i];
      out.add(_Bubble(
        msg: msg,
        mine: msg['user_id'] == myId,
        showName: widget.isGroup,
        onLongPress: () => _actions(msg),
        th: _th,
      ));
      final d = DateTime.parse(msg['created_at'].toString()).toLocal();
      final older = i + 1 < msgs.length ? DateTime.parse(msgs[i + 1]['created_at'].toString()).toLocal() : null;
      if (older == null || older.day != d.day || older.month != d.month || older.year != d.year) {
        out.add(Center(
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            decoration: BoxDecoration(color: softPrimary(context), borderRadius: BorderRadius.circular(14)),
            child: m.Text(dayLabel(d), style: const TextStyle(fontSize: 12)),
          ),
        ));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<String>(
      valueListenable: appLang,
      builder: (context, _, __) => ValueListenableBuilder<int>(
        valueListenable: wallpaperIdx,
        builder: (context, wp, ___) => _themed(Scaffold(
          backgroundColor: () {
            final w = wallpapers[(_wpShared ?? wp).clamp(0, wallpapers.length - 1).toInt()];
            final th = chatThemeOf(_wpShared ?? wp);
            if (th != null) return th.bg.first;
            return dark ? w.$3 : w.$2;
          }(),
          appBar: AppBar(
            titleSpacing: 0,
            backgroundColor: Colors.transparent,
            scrolledUnderElevation: 0,
            title: InkWell(
              onTap: _openProfile,
              child: Row(children: [
                ValueListenableBuilder<Set<String>>(
                  valueListenable: onlineUsers,
                  builder: (context, on, _) => Avatar(widget.title,
                      uid: widget.otherId,
                      gid: widget.isGroup ? widget.conversationId.toString() : null,
                      radius: 20,
                      viewable: !widget.isGroup,
                      group: widget.isGroup,
                      online: !widget.isGroup && on.contains(widget.otherId)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    m.Text(tr(widget.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    _status(),
                  ]),
                ),
              ]),
            ),
            actions: [
              IconButton(
                  icon: const Icon(Icons.call_outlined),
                  onPressed: () => _call(false)),
              IconButton(
                  icon: const Icon(Icons.videocam_outlined),
                  onPressed: () => _call(true)),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'wallpaper') {
                    Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => ChatThemePicker(
                                conversationId: widget.conversationId.toString(),
                                current: _wpShared ?? wallpaperIdx.value,
                                onPicked: (i) => setState(() => _wpShared = i))));
                  } else if (v == 'members') {
                    _openProfile();
                  } else if (v == 'addmember') {
                    _addMembers();
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'wallpaper', child: m.Text(t('চ্যাট থিম (দুজনেরই বদলাবে)', 'Chat theme (shared)'))),
                  if (widget.isGroup)
                    PopupMenuItem(value: 'members', child: m.Text(t('মেম্বার', 'Members'))),
                  if (widget.isGroup)
                    PopupMenuItem(value: 'addmember', child: m.Text(t('মেম্বার যোগ করো', 'Add member'))),
                ],
              ),
            ],
          ),
          body: _backdrop(Column(children: [
            Expanded(
              child: StreamBuilder<List<Map<String, dynamic>>>(
                stream: _stream,
                builder: (context, snapshot) {
                  final live = snapshot.data;
                  if (live != null) _saveMsgs(live);
                  if (snapshot.hasError && live == null && _cachedMsgs == null) {
                    return Center(child: m.Text('${t('এরর', 'Error')}: ${snapshot.error}'));
                  }
                  final messages = live ?? _cachedMsgs;
                  if (messages == null) return const Center(child: CircularProgressIndicator());
                  WidgetsBinding.instance.addPostFrameCallback((_) => _markRead(messages));
                  if (messages.isEmpty) {
                    return Center(
                        child: m.Text(t('এখনো কোনো মেসেজ নেই। প্রথম মেসেজটা পাঠাও!', 'No messages yet. Send the first one!')));
                  }
                  final items = _items(messages);
                  return ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    itemCount: items.length,
                    itemBuilder: (context, i) => items[i],
                  );
                },
              ),
            ),
            if (_editing != null)
              Container(
                color: softPrimary(context),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Row(children: [
                  const Icon(Icons.edit, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: m.Text(t('মেসেজ এডিট করছ', 'Editing message'))),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      setState(() => _editing = null);
                      _controller.clear();
                    },
                  ),
                ]),
              ),
            SafeArea(
              child: Padding(padding: const EdgeInsets.fromLTRB(8, 4, 8, 8), child: _inputBar(context)),
            ),
          ])),
        )),
      ),
    );
  }
}

// ---------------- মেসেজ বাবল (ফ্ল্যাট, পরিচ্ছন্ন) ----------------
class _Bubble extends StatelessWidget {
  final Map<String, dynamic> msg;
  final bool mine;
  final bool showName;
  final VoidCallback onLongPress;
  final ChatThemeDef? th;

  const _Bubble({required this.msg, required this.mine, required this.showName, required this.onLongPress, this.th});

  Widget _ticks(BuildContext context, {Color? color}) {
    final read = msg['read_at'] != null;
    final primary = Theme.of(context).colorScheme.primary;
    return Icon(read ? Icons.done_all : Icons.done,
        size: 16, color: color ?? (read ? primary : Theme.of(context).hintColor));
  }

  Widget _meta(BuildContext context, {bool onImage = false}) {
    final deleted = msg['deleted'] == true;
    final c = (onImage || (th == null && mine)) ? Colors.white70 : Theme.of(context).hintColor;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (msg['edited_at'] != null && !deleted)
        m.Text('${t('সম্পাদিত', 'edited')} · ', style: TextStyle(fontSize: 11, color: c)),
      m.Text(timeOf(msg['created_at']), style: TextStyle(fontSize: 11, color: c)),
      if (mine) ...[const SizedBox(width: 3), _ticks(context, color: (onImage || (th == null && mine)) ? Colors.white : null)],
    ]);
  }

  Widget _reactionChips(BuildContext context) {
    final r = msg['reactions'];
    if (r is! Map || r.isEmpty) return const SizedBox.shrink();
    final counts = <String, int>{};
    for (final e in r.values) {
      counts[e.toString()] = (counts[e.toString()] ?? 0) + 1;
    }
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 2),
      child: Wrap(spacing: 4, children: [
        for (final e in counts.entries)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(color: cardBg(context), borderRadius: BorderRadius.circular(12)),
            child: m.Text(e.value > 1 ? '${e.key} ${e.value}' : e.key, style: const TextStyle(fontSize: 13)),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final kind = (msg['kind'] ?? 'text') as String;
    final path = msg['media_path'] as String?;
    final deleted = msg['deleted'] == true;
    final bubbleColor = mine
        ? curColor.c1
        : (dark ? const Color(0xFF262840) : const Color(0xFFF1F2F6));
    final fg = mine ? Colors.white : (dark ? Colors.white : const Color(0xFF1B1B2F));
    final bubbleC = th != null ? (mine ? th!.mine : th!.theirs) : bubbleColor;
    final fgC = th != null ? (mine ? th!.mineText : th!.theirText) : fg;
    final isImage = !deleted && path != null && kind == 'image';

    Widget body;
    if (deleted) {
      body = m.Text(t('এই মেসেজ মুছে ফেলা হয়েছে', 'This message was deleted'),
          style: TextStyle(fontSize: 14, fontStyle: FontStyle.italic, color: Theme.of(context).hintColor));
    } else if (isImage) {
      body = FutureBuilder<String>(
        future: signedUrl(path),
        builder: (c, s) {
          if (!s.hasData) {
            return const SizedBox(width: 220, height: 150, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
          }
          return GestureDetector(
            onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => ImageViewPage(url: s.data!))),
            child: Stack(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(s.data!,
                    width: 230,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox(width: 230, height: 150, child: Icon(Icons.broken_image, size: 48))),
              ),
              Positioned(
                right: 8,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(10)),
                  child: _meta(context, onImage: true),
                ),
              ),
              Positioned(
                right: 6,
                top: 6,
                child: GestureDetector(
                  onTap: () => downloadMedia(c, s.data!, (msg['media_name'] ?? 'photo.jpg').toString()),
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: const BoxDecoration(color: Colors.black45, shape: BoxShape.circle),
                    child: const Icon(Icons.download_rounded, size: 18, color: Colors.white),
                  ),
                ),
              ),
            ]),
          );
        },
      );
    } else if (path != null && kind == 'voice') {
      body = VoiceBubble(path: path, durationMs: (msg['duration_ms'] as num?)?.toInt() ?? 0, color: scheme.primary);
    } else if (path != null && kind == 'file') {
      final nm = (msg['media_name'] ?? 'file').toString();
      final isVid = isVideoName(nm.contains('.') ? nm : path);
      body = FutureBuilder<String>(
        future: signedUrl(path),
        builder: (c, sn) {
          final u = sn.data;
          if (isVid) {
            return u == null
                ? const SizedBox(width: 250, height: 140, child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
                : InlineVideo(url: u, title: nm);
          }
          return Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: InkWell(
                onTap: u == null ? null : () => launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.insert_drive_file, size: 34, color: scheme.primary),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      m.Text(nm, maxLines: 2, style: TextStyle(color: fgC)),
                      m.Text(fmtSize(msg['media_size']), style: TextStyle(fontSize: 11, color: Theme.of(context).hintColor)),
                    ]),
                  ),
                ]),
              ),
            ),
            IconButton(
              tooltip: t('ডাউনলোড', 'Download'),
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.download_rounded, color: scheme.primary),
              onPressed: u == null ? null : () => downloadMedia(context, u, nm),
            ),
          ]);
        },
      );
    } else {
      body = linkedText(context, (msg['content'] ?? '').toString(), TextStyle(fontSize: 16, color: fgC));
    }

    final bubble = Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: isImage ? const EdgeInsets.all(3) : const EdgeInsets.fromLTRB(12, 8, 12, 6),
      constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
      decoration: BoxDecoration(
        color: (th == null && mine) ? null : bubbleC,
        gradient: (th == null && mine) ? curColor.grad : null,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(20),
          topRight: const Radius.circular(20),
          bottomLeft: Radius.circular(mine ? 20 : 5),
          bottomRight: Radius.circular(mine ? 5 : 20),
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
        if (!mine && showName && !isImage)
          Align(
            alignment: Alignment.centerLeft,
            child: GestureDetector(
              onTap: () {
                final u = msg['user_id'] as String?;
                if (u != null) Navigator.push(context, MaterialPageRoute(builder: (_) => UserProfilePage(uid: u)));
              },
              child: m.Text((msg['username'] ?? '').toString(),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: scheme.primary)),
            ),
          ),
        Align(alignment: Alignment.centerLeft, child: body),
        if (!isImage) ...[const SizedBox(height: 2), _meta(context)],
      ]),
    );

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [bubble, _reactionChips(context)],
        ),
      ),
    );
  }
}

// ---------------- ভয়েস মেসেজ: ওয়েভফর্ম প্লেয়ার ----------------
class VoiceBubble extends StatefulWidget {
  final String path;
  final int durationMs;
  final Color color;
  const VoiceBubble({super.key, required this.path, required this.durationMs, required this.color});

  @override
  State<VoiceBubble> createState() => _VoiceBubbleState();
}

class _VoiceBubbleState extends State<VoiceBubble> {
  AudioPlayer? _p;
  bool _playing = false;
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;
  final List<StreamSubscription> _subs = [];

  @override
  void initState() {
    super.initState();
    _dur = Duration(milliseconds: widget.durationMs);
  }

  Future<void> _toggle() async {
    try {
      if (_p == null) {
        final p = AudioPlayer();
        _p = p;
        _subs.add(p.onPlayerStateChanged.listen((s) {
          if (mounted) setState(() => _playing = s == PlayerState.playing);
        }));
        _subs.add(p.onPositionChanged.listen((d) {
          if (mounted) setState(() => _pos = d);
        }));
        _subs.add(p.onDurationChanged.listen((d) {
          if (mounted && d.inMilliseconds > 0) setState(() => _dur = d);
        }));
        _subs.add(p.onPlayerComplete.listen((_) {
          if (mounted) {
            setState(() {
              _playing = false;
              _pos = Duration.zero;
            });
          }
        }));
        await p.play(UrlSource(await signedUrl(widget.path)));
      } else if (_playing) {
        await _p!.pause();
      } else {
        await _p!.resume();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _p?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = _dur.inMilliseconds;
    final progress = total == 0 ? 0.0 : (_pos.inMilliseconds / total).clamp(0.0, 1.0);
    final seed = widget.path.hashCode;
    final shown = _playing || _pos > Duration.zero ? _pos : _dur;
    const n = 30;
    return SizedBox(
      width: 220,
      child: Row(children: [
        InkWell(
          onTap: _toggle,
          child: Icon(_playing ? Icons.pause : Icons.play_arrow, size: 32, color: widget.color),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: SizedBox(
            height: 30,
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.center, children: [
              for (var i = 0; i < n; i++)
                Container(
                  width: 2.2,
                  height: 6 + 22 * (((seed >> (i % 24)) & 7) / 7.0) * (0.45 + 0.55 * (1 - ((i - n / 2).abs() / (n / 2)) * 0.5)),
                  decoration: BoxDecoration(
                    color: i / n <= progress ? widget.color : widget.color.withAlpha(90),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        m.Text(mmss(shown.inSeconds), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
      ]),
    );
  }
}

Future<void> saveImageUrl(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final r = await http.get(Uri.parse(url));
    if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
    final segs = Uri.parse(url).pathSegments;
    var name = segs.isNotEmpty ? segs.last : 'image.jpg';
    if (!name.contains('.')) name = '$name.jpg';
    final path = await FilePicker.platform.saveFile(fileName: name, bytes: r.bodyBytes);
    if (path != null) {
      messenger.showSnackBar(SnackBar(content: m.Text(t('ছবি সেভ হয়েছে', 'Photo saved'))));
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: m.Text(t('সেভ হয়নি: $e', 'Could not save: $e'))));
  }
}

class ImageViewPage extends StatelessWidget {
  final String url;
  final bool canSave;
  const ImageViewPage({super.key, required this.url, this.canSave = true});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          if (canSave)
            IconButton(
              tooltip: t('সেভ করো', 'Save'),
              icon: const Icon(Icons.download),
              onPressed: () => saveImageUrl(context, url),
            ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(
          child: Image.network(url,
              errorBuilder: (_, __, ___) => const Icon(Icons.broken_image, color: Colors.white, size: 64)),
        ),
      ),
    );
  }
}

class _Pending {
  final String kind, name, ext;
  final Uint8List bytes;
  _Pending(this.kind, this.bytes, this.name, this.ext);
}
