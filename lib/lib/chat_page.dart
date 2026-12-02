import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'i18n.dart';
import 'main.dart';
import 'settings_page.dart' show mimeOf;
import 'widgets.dart';

const chatSeeds = <Color>[
  Colors.teal,
  Colors.blue,
  Colors.indigo,
  Colors.purple,
  Colors.pink,
  Colors.red,
  Colors.orange,
  Colors.green,
  Colors.brown,
  Colors.blueGrey,
];

final Map<String, Future<String>> _urlCache = {};

Future<String> signedUrl(String path) => _urlCache.putIfAbsent(
    path, () => supabase.storage.from('chat-media').createSignedUrl(path, 60 * 60 * 6));

String fmtSize(dynamic bytes) {
  final b = (bytes as num?)?.toDouble() ?? 0;
  if (b < 1024) return '${b.toInt()} B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
  return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
}

String mmss(int secs) =>
    '${(secs ~/ 60).toString().padLeft(2, '0')}:${(secs % 60).toString().padLeft(2, '0')}';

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
  int _themeIdx = 0;
  bool _hasText = false;
  bool _uploading = false;
  bool _recording = false;
  int _recSecs = 0;
  Timer? _recTimer;
  final _rec = AudioRecorder();

  @override
  void initState() {
    super.initState();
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
  }

  Future<void> _loadTheme() async {
    final p = await SharedPreferences.getInstance();
    final i = p.getInt('ct_${widget.conversationId}') ?? 0;
    if (mounted) setState(() => _themeIdx = i.clamp(0, chatSeeds.length - 1));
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
            .select('id,username,last_seen,sound,avatar_url')
            .eq('id', widget.otherId!)
            .single();
        profiles[widget.otherId!] = Map<String, dynamic>.from(p);
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  @override
  void dispose() {
    if (openConversationId == widget.conversationId) openConversationId = null;
    _recTimer?.cancel();
    _rec.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: m.Text(s)));
  }

  // ---------- টেক্সট পাঠানো / এডিট ----------
  Future<void> _send() async {
    final text = _controller.text.trim();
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

  // ---------- ছবি / ফাইল / ভয়েস পাঠানো ----------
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
      final res = await FilePicker.platform.pickFiles(type: type, withData: true);
      if (res == null || res.files.isEmpty) return;
      final f = res.files.first;
      final bytes = f.bytes;
      if (bytes == null) return;
      if (bytes.length > 25 * 1024 * 1024) {
        _snack(t('ফাইল ২৫ MB-এর বেশি হতে পারবে না', 'File must be under 25 MB'));
        return;
      }
      var ext = (f.extension ?? 'bin').toLowerCase();
      if (!RegExp(r'^[a-z0-9]{1,8}$').hasMatch(ext)) ext = 'bin';
      await _sendMedia(kind: kind, bytes: bytes, name: f.name, ext: ext);
    } catch (e) {
      _snack(t('ফাইল বাছাই করা যায়নি: $e', 'Could not pick file: $e'));
    }
  }

  void _attachSheet() {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.image),
              title: m.Text(t('ছবি', 'Photo')),
              onTap: () {
                Navigator.pop(context);
                _pick(FileType.image, 'image');
              },
            ),
            ListTile(
              leading: const Icon(Icons.insert_drive_file),
              title: m.Text(t('ফাইল', 'File')),
              onTap: () {
                Navigator.pop(context);
                _pick(FileType.any, 'file');
              },
            ),
          ],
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
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/v_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: path);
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
      if (!send || path == null) return;
      if (secs < 1) return;
      final bytes = await File(path).readAsBytes();
      await _sendMedia(
          kind: 'voice',
          bytes: bytes,
          name: 'voice.m4a',
          ext: 'm4a',
          durationMs: secs * 1000);
    } catch (e) {
      _snack(t('ভয়েস পাঠানো যায়নি: $e', 'Could not send voice: $e'));
    }
  }

  // ---------- মোছা / অ্যাকশন ----------
  Future<void> _delete(Map<String, dynamic> msg) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: m.Text(t('মেসেজ মুছবে?', 'Delete message?')),
        content: m.Text(t('এটা সবার কাছ থেকেই মুছে যাবে।', 'It will be deleted for everyone.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: m.Text(t('না', 'No'))),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: m.Text(t('মুছো', 'Delete'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await supabase
          .from('messages')
          .update({'deleted': true, 'content': ''}).eq('id', msg['id']);
    } catch (e) {
      _snack(t('মোছা যায়নি: $e', "Couldn't delete: $e"));
    }
  }

  void _actions(Map<String, dynamic> msg) {
    if (msg['deleted'] == true) return;
    final mine = msg['user_id'] == myId;
    final isText = (msg['kind'] ?? 'text') == 'text';
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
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
          ],
        ),
      ),
    );
  }

  // ---------- থিম বদলানো ----------
  void _pickTheme() {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              m.Text(t('এই চ্যাটের থিম', 'Chat theme'),
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 16),
              Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  for (var i = 0; i < chatSeeds.length; i++)
                    GestureDetector(
                      onTap: () async {
                        setState(() => _themeIdx = i);
                        final p = await SharedPreferences.getInstance();
                        await p.setInt('ct_${widget.conversationId}', i);
                        if (mounted) Navigator.pop(context);
                      },
                      child: CircleAvatar(
                        radius: 20,
                        backgroundColor: chatSeeds[i],
                        child: i == _themeIdx
                            ? const Icon(Icons.check, color: Colors.white)
                            : null,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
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
            builder: (context, on, _) => ListView(
              shrinkWrap: true,
              children: [
                for (final id in _memberIds)
                  ListTile(
                    leading: Avatar(nameOf(id), uid: id, radius: 18, online: on.contains(id)),
                    title: m.Text(id == myId ? '${nameOf(id)} (${t('আমি', 'me')})' : nameOf(id)),
                    subtitle: m.Text(on.contains(id)
                        ? t('অনলাইন', 'Online')
                        : '${t('শেষ দেখা', 'Last seen')}: ${fmtFull(profiles[id]?['last_seen'])}'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _status() {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: onlineUsers,
      builder: (context, on, _) {
        const small = TextStyle(fontSize: 12);
        if (widget.isGroup) {
          final cnt = _memberIds.where(on.contains).length;
          return m.Text(
              t('${_memberIds.length} জন মেম্বার · $cnt জন অনলাইন',
                  '${_memberIds.length} members · $cnt online'),
              style: small);
        }
        if (on.contains(widget.otherId)) {
          return m.Text(t('অনলাইন', 'Online'),
              style: const TextStyle(fontSize: 12, color: Colors.green));
        }
        final ls = profiles[widget.otherId]?['last_seen'];
        return m.Text(ls == null ? '' : '${t('শেষ দেখা', 'Last seen')}: ${fmtFull(ls)}',
            style: small);
      },
    );
  }

  Widget _inputBar(BuildContext context) {
    if (_recording) {
      return Row(
        children: [
          IconButton(
            icon: const Icon(Icons.delete, color: Colors.red),
            onPressed: () => _stopRec(false),
          ),
          const Icon(Icons.fiber_manual_record, color: Colors.red, size: 14),
          const SizedBox(width: 6),
          m.Text(mmss(_recSecs), style: const TextStyle(fontSize: 16)),
          const Spacer(),
          m.Text(t('রেকর্ড হচ্ছে...', 'Recording...')),
          const SizedBox(width: 8),
          IconButton.filled(
            icon: const Icon(Icons.send),
            onPressed: () => _stopRec(true),
          ),
        ],
      );
    }
    return Row(
      children: [
        IconButton(
          icon: _uploading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.attach_file),
          onPressed: _uploading ? null : _attachSheet,
        ),
        Expanded(
          child: TextField(
            controller: _controller,
            minLines: 1,
            maxLines: 5,
            decoration: InputDecoration(
              hintText: t('মেসেজ লেখো...', 'Type a message...'),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
          ),
        ),
        const SizedBox(width: 8),
        (_hasText || _editing != null)
            ? IconButton.filled(
                onPressed: _send,
                icon: Icon(_editing != null ? Icons.check : Icons.send),
              )
            : IconButton.filled(
                onPressed: _uploading ? null : _startRec,
                icon: const Icon(Icons.mic),
              ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: chatSeeds[_themeIdx],
      brightness: Theme.of(context).brightness,
    );
    return ValueListenableBuilder<String>(
      valueListenable: appLang,
      builder: (context, _, __) => Theme(
        data: Theme.of(context).copyWith(colorScheme: scheme),
        child: Builder(
          builder: (context) => Scaffold(
            backgroundColor:
                Color.alphaBlend(scheme.primary.withAlpha(14), scheme.surface),
            appBar: AppBar(
              title: InkWell(
                onTap: _showMembers,
                child: Row(
                  children: [
                    ValueListenableBuilder<Set<String>>(
                      valueListenable: onlineUsers,
                      builder: (context, on, _) => Avatar(widget.title,
                          uid: widget.otherId,
                          radius: 20,
                          group: widget.isGroup,
                          online: !widget.isGroup && on.contains(widget.otherId)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          m.Text(tr(widget.title),
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          _status(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                IconButton(
                  icon: const Icon(Icons.palette),
                  tooltip: t('থিম', 'Theme'),
                  onPressed: _pickTheme,
                ),
              ],
            ),
            body: Column(
              children: [
                Expanded(
                  child: StreamBuilder<List<Map<String, dynamic>>>(
                    stream: _stream,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Center(child: m.Text('${t('এরর', 'Error')}: ${snapshot.error}'));
                      }
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final messages = snapshot.data!;
                      if (messages.isEmpty) {
                        return Center(
                            child: m.Text(t('এখনো কোনো মেসেজ নেই। প্রথম মেসেজটা পাঠাও!',
                                'No messages yet. Send the first one!')));
                      }
                      return ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.all(12),
                        itemCount: messages.length,
                        itemBuilder: (context, i) {
                          final msg = messages[i];
                          return _Bubble(
                            msg: msg,
                            mine: msg['user_id'] == myId,
                            showName: widget.isGroup,
                            onLongPress: () => _actions(msg),
                          );
                        },
                      );
                    },
                  ),
                ),
                if (_editing != null)
                  Container(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Row(
                      children: [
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
                      ],
                    ),
                  ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                    child: _inputBar(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------- মেসেজ বাবল ----------------
class _Bubble extends StatelessWidget {
  final Map<String, dynamic> msg;
  final bool mine;
  final bool showName;
  final VoidCallback onLongPress;

  const _Bubble({
    required this.msg,
    required this.mine,
    required this.showName,
    required this.onLongPress,
  });

  Widget _body(BuildContext context, ColorScheme scheme) {
    final kind = (msg['kind'] ?? 'text') as String;
    final path = msg['media_path'] as String?;
    if (msg['deleted'] == true) {
      return m.Text(t('এই মেসেজ মুছে ফেলা হয়েছে', 'This message was deleted'),
          style: TextStyle(
              fontSize: 14, fontStyle: FontStyle.italic, color: scheme.onSurfaceVariant));
    }
    if (path != null && kind == 'image') {
      return FutureBuilder<String>(
        future: signedUrl(path),
        builder: (c, s) {
          if (!s.hasData) {
            return const SizedBox(
                width: 200,
                height: 140,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
          }
          return GestureDetector(
            onTap: () => Navigator.push(
                c, MaterialPageRoute(builder: (_) => ImageViewPage(url: s.data!))),
            onLongPress: onLongPress,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(s.data!,
                  width: 220,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const Icon(Icons.broken_image, size: 48)),
            ),
          );
        },
      );
    }
    if (path != null && kind == 'voice') {
      return VoiceBubble(path: path, durationMs: (msg['duration_ms'] as num?)?.toInt() ?? 0);
    }
    if (path != null && kind == 'file') {
      return InkWell(
        onTap: () async {
          try {
            final u = await signedUrl(path);
            await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
          } catch (_) {}
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.insert_drive_file, size: 34),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  m.Text((msg['media_name'] ?? 'file').toString(), maxLines: 2),
                  m.Text(fmtSize(msg['media_size']),
                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return m.Text((msg['content'] ?? '').toString(), style: const TextStyle(fontSize: 16));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final deleted = msg['deleted'] == true;
    final small = TextStyle(fontSize: 10, color: scheme.onSurfaceVariant);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
          decoration: BoxDecoration(
            color: mine ? scheme.primaryContainer : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!mine && showName)
                m.Text((msg['username'] ?? '').toString(),
                    style: TextStyle(
                        fontSize: 12, fontWeight: FontWeight.bold, color: scheme.primary)),
              _body(context, scheme),
              const SizedBox(height: 2),
              m.Text(
                '${fmtFull(msg['created_at'])}${msg['edited_at'] != null && !deleted ? ' · ${t('সম্পাদিত', 'edited')}' : ''}',
                style: small,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------- ভয়েস মেসেজ প্লেয়ার ----------------
class VoiceBubble extends StatefulWidget {
  final String path;
  final int durationMs;
  const VoiceBubble({super.key, required this.path, required this.durationMs});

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
        final url = await signedUrl(widget.path);
        await p.play(UrlSource(url));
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
    final value = total == 0 ? 0.0 : (_pos.inMilliseconds / total).clamp(0.0, 1.0);
    final shown = _playing || _pos > Duration.zero ? _pos : _dur;
    return SizedBox(
      width: 200,
      child: Row(
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(_playing ? Icons.pause_circle_filled : Icons.play_circle_fill, size: 34),
            onPressed: _toggle,
          ),
          Expanded(child: LinearProgressIndicator(value: value)),
          const SizedBox(width: 8),
          m.Text(mmss(shown.inSeconds), style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}

class ImageViewPage extends StatelessWidget {
  final String url;
  const ImageViewPage({super.key, required this.url});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
      body: Center(
        child: InteractiveViewer(
          child: Image.network(url, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image, color: Colors.white, size: 64)),
        ),
      ),
    );
  }
}
