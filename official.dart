import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'i18n.dart';
import 'main.dart';
import 'popup_banner.dart' show navKey, showMessagePopup;
import 'chat_page.dart' show ImageViewPage;

/// "MyChat" অফিশিয়াল অ্যাকাউন্ট: অ্যাডমিন (কর্তৃপক্ষ) ঘোষণা পাঠায়, সব ইউজার চ্যাট তালিকায় পায়।
/// একটা মেসেজ = সার্ভারে একটাই সারি (announcements), প্রতি ইউজারের জন্য আলাদা কপি হয় না।
class Official {
  static final last = ValueNotifier<Map<String, dynamic>?>(null);
  static final unread = ValueNotifier<int>(0);
  static final isAdmin = ValueNotifier<bool>(false);
  static final tick = ValueNotifier<int>(0); // নতুন/মোছা ঘোষণা এলে বাড়ে
  static bool viewing = false;
  static RealtimeChannel? _ch;

  static Future<void> init() async {
    try {
      await _ch?.unsubscribe();
      _ch = supabase
          .channel('official_announcements')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'announcements',
            callback: (_) => refresh(),
          )
          .subscribe();
      await checkAdmin();
      await refresh();
    } catch (_) {}
  }

  /// আমি অ্যাডমিন কিনা (পেজ খুললেও আবার দেখা হয়, যাতে অ্যাপ রিস্টার্ট না লাগে)
  static Future<void> checkAdmin() async {
    try {
      final a = await supabase.from('admins').select('user_id').eq('user_id', myId).maybeSingle();
      isAdmin.value = a != null;
    } catch (_) {
      isAdmin.value = false;
    }
  }

  static Future<void> stop() async {
    try {
      await _ch?.unsubscribe();
    } catch (_) {}
    _ch = null;
    last.value = null;
    unread.value = 0;
    isAdmin.value = false;
  }

  static Future<void> refresh() async {
    try {
      final p = await SharedPreferences.getInstance();
      final seen = p.getString('official_seen_$myId') ?? '1970-01-01T00:00:00Z';
      final rows = await supabase.from('announcements').select().order('created_at', ascending: false).limit(1);
      final prev = last.value;
      last.value = rows.isEmpty ? null : Map<String, dynamic>.from(rows.first);
      // অ্যাপ খোলা অবস্থায় নতুন ঘোষণা এলে পপআপ কার্ড দেখাও
      final cur = last.value;
      if (!viewing && prev != null && cur != null && cur['created_at'].toString().compareTo(prev['created_at'].toString()) > 0) {
        showMessagePopup(
          title: 'MyChat',
          body: '${cur['text']}',
          verified: true,
          onTap: () => navKey.currentState?.push(MaterialPageRoute(builder: (_) => const OfficialPage())),
        );
      }
      if (viewing) {
        await markSeen();
      } else {
        final n = await supabase.from('announcements').select('id').gt('created_at', seen).limit(99);
        unread.value = n.length;
      }
      tick.value++;
    } catch (_) {}
  }

  static Future<void> markSeen() async {
    final l = last.value;
    unread.value = 0;
    if (l == null) return;
    final p = await SharedPreferences.getInstance();
    await p.setString('official_seen_$myId', l['created_at'].toString());
  }
}

String _when(dynamic iso) {
  final d = DateTime.parse(iso.toString()).toLocal();
  final now = DateTime.now();
  final hm = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  if (d.year == now.year && d.month == now.month && d.day == now.day) return hm;
  return '${d.day}/${d.month}/${d.year} $hm';
}

Widget _officialAvatar(double r) => ClipOval(
      child: Image.asset('assets/icon.png', width: r * 2, height: r * 2, fit: BoxFit.cover),
    );

/// চ্যাট তালিকায় ওপরে পিন করা "MyChat" লাইন
class OfficialTile extends StatelessWidget {
  const OfficialTile({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([Official.last, Official.unread]),
      builder: (context, _) {
        final l = Official.last.value;
        final n = Official.unread.value;
        return ListTile(
          leading: _officialAvatar(26),
          title: Row(children: [
            const m.Text('MyChat', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(width: 4),
            Icon(Icons.verified, size: 17, color: Theme.of(context).colorScheme.primary),
          ]),
          subtitle: m.Text(
            l == null ? t('অফিশিয়াল ঘোষণা', 'Official announcements') : '${l['text']}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: n > 0 ? FontWeight.w700 : FontWeight.normal),
          ),
          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (l != null) m.Text(_when(l['created_at']), style: TextStyle(fontSize: 11, color: Theme.of(context).hintColor)),
            if (n > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Badge(backgroundColor: Colors.red, textColor: Colors.white, label: m.Text(n >= 99 ? '99+' : '$n')),
              ),
          ]),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OfficialPage())),
        );
      },
    );
  }
}

class OfficialPage extends StatefulWidget {
  const OfficialPage({super.key});

  @override
  State<OfficialPage> createState() => _OfficialPageState();
}

class _OfficialPageState extends State<OfficialPage> {
  final _c = TextEditingController();
  final _sc = ScrollController();
  List<Map<String, dynamic>> _items = [];
  bool _loading = true, _sending = false;
  final _rec = AudioRecorder();
  bool _recording = false;
  int _recSecs = 0;
  Timer? _recT;

  @override
  void initState() {
    super.initState();
    Official.viewing = true;
    Official.markSeen();
    Official.tick.addListener(_load);
    Official.checkAdmin();
    _load();
  }

  @override
  void dispose() {
    Official.viewing = false;
    Official.tick.removeListener(_load);
    Official.markSeen();
    _recT?.cancel();
    _rec.dispose();
    _c.dispose();
    _sc.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await supabase.from('announcements').select().order('created_at', ascending: false).limit(200);
      if (!mounted) return;
      setState(() {
        _items = [for (final r in rows.reversed) Map<String, dynamic>.from(r)];
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_sc.hasClients) _sc.jumpTo(_sc.position.maxScrollExtent);
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    final txt = _c.text.trim();
    if (txt.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await supabase.from('announcements').insert({'text': txt, 'created_by': myId});
      _c.clear();
      await _load();
    } catch (e) {
      final s = '$e';
      final msg = (s.contains('row-level security') || s.contains('42501'))
          ? t('পাঠানো যায়নি: এই অ্যাকাউন্ট অ্যাডমিন তালিকায় নেই (admins টেবিল দেখো)', 'Not sent: this account is not in the admins table')
          : (s.contains('announcements') && (s.contains('does not exist') || s.contains('PGRST205')))
              ? t('পাঠানো যায়নি: announcements টেবিল বানানো হয়নি (SQL চালাও)', 'Not sent: announcements table is missing (run the SQL)')
              : s;
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: m.Text(msg)));
    }
    if (mounted) setState(() => _sending = false);
  }

  void _err(Object e) {
    final s = '$e';
    final msg = (s.contains('row-level security') || s.contains('42501'))
        ? t('পাঠানো যায়নি: এই অ্যাকাউন্ট অ্যাডমিন নয় (SQL চালিয়েছ?)', 'Not sent: not an admin (did you run the SQL?)')
        : (s.contains('Bucket not found') || s.contains('kind') || s.contains('file_url'))
            ? t('SQL চালাওনি: official_media_setup.sql Run করো', 'Run official_media_setup.sql in Supabase first')
            : s;
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: m.Text(msg)));
  }

  Future<void> _sendMedia(String kind, Uint8List bytes, String name, String ext, {int? ms}) async {
    setState(() => _sending = true);
    try {
      final path = 'a/${DateTime.now().millisecondsSinceEpoch}.$ext';
      final ct = kind == 'image' ? 'image/${ext == 'jpg' ? 'jpeg' : ext}' : kind == 'video' ? 'video/mp4' : kind == 'voice' ? 'audio/mp4' : 'application/octet-stream';
      await supabase.storage.from('official-media').uploadBinary(path, bytes, fileOptions: FileOptions(contentType: ct));
      final url = supabase.storage.from('official-media').getPublicUrl(path);
      final label = kind == 'image' ? '🖼 Photo' : kind == 'video' ? '🎬 Video' : kind == 'voice' ? '🎤 Voice message' : '📎 $name';
      await supabase.from('announcements').insert({
        'text': label, 'created_by': myId, 'kind': kind, 'file_url': url, 'file_name': name, 'duration_ms': ms,
      });
      await _load();
    } catch (e) {
      _err(e);
    }
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _pick(String kind) async {
    try {
      final res = await FilePicker.platform.pickFiles(
          type: kind == 'image' ? FileType.image : kind == 'video' ? FileType.video : FileType.any, withData: true);
      final f = res?.files.first;
      final b = f?.bytes;
      if (f == null || b == null) return;
      if (b.length > 45 * 1024 * 1024) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: m.Text(t('ফাইল ৪৫ MB-এর বেশি হতে পারবে না', 'File must be under 45 MB'))));
        return;
      }
      var ext = (f.extension ?? 'bin').toLowerCase();
      if (!RegExp(r'^[a-z0-9]{1,6}$').hasMatch(ext)) ext = 'bin';
      await _sendMedia(kind, b, f.name, ext);
    } catch (e) {
      _err(e);
    }
  }

  Future<void> _toggleRec() async {
    try {
      if (!_recording) {
        if (!await _rec.hasPermission()) return;
        final dir = await getTemporaryDirectory();
        await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: '${dir.path}/o_${DateTime.now().millisecondsSinceEpoch}.m4a');
        _recSecs = 0;
        _recT = Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted) setState(() => _recSecs++);
        });
        setState(() => _recording = true);
      } else {
        _recT?.cancel();
        final path = await _rec.stop();
        final secs = _recSecs;
        setState(() => _recording = false);
        if (path == null || secs < 1) return;
        final bytes = await File(path).readAsBytes();
        await _sendMedia('voice', bytes, 'voice.m4a', 'm4a', ms: secs * 1000);
      }
    } catch (e) {
      setState(() => _recording = false);
      _err(e);
    }
  }

  Widget _body(Map<String, dynamic> it, ColorScheme cs) {
    final kind = '${it['kind'] ?? 'text'}';
    final url = it['file_url'] as String?;
    final fg = cs.onPrimaryContainer;
    if (url == null || kind == 'text') {
      return _Linkified('${it['text']}', style: TextStyle(fontSize: 15, color: fg), linkColor: cs.primary);
    }
    if (kind == 'image') {
      return GestureDetector(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ImageViewPage(url: url))),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.network(url, width: 240, fit: BoxFit.cover,
              loadingBuilder: (c, w, p) => p == null ? w : const SizedBox(width: 240, height: 160, child: Center(child: CircularProgressIndicator())),
              errorBuilder: (_, __, ___) => const SizedBox(width: 240, height: 80, child: Icon(Icons.broken_image))),
        ),
      );
    }
    if (kind == 'voice') return _OfficialVoice(url: url, ms: (it['duration_ms'] as num?)?.toInt() ?? 0, color: cs.primary);
    final isVideo = kind == 'video';
    return InkWell(
      onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(isVideo ? Icons.play_circle_fill : Icons.insert_drive_file, size: 38, color: cs.primary),
        const SizedBox(width: 8),
        Flexible(child: m.Text(isVideo ? t('ভিডিও চালাও', 'Play video') : '${it['file_name'] ?? it['text']}', style: TextStyle(color: fg, fontWeight: FontWeight.w600))),
      ]),
    );
  }

  Future<void> _delete(Map<String, dynamic> it) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: m.Text(t('ঘোষণাটি মুছবে?', 'Delete this announcement?')),
        content: m.Text(t('এটা সবার কাছ থেকে মুছে যাবে।', 'It will be removed for everyone.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: m.Text(t('না', 'No'))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: m.Text(t('মুছো', 'Delete'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await supabase.from('announcements').delete().eq('id', it['id']);
      await _load();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(children: [
          _officialAvatar(18),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const m.Text('MyChat', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(width: 4),
              Icon(Icons.verified, size: 17, color: cs.primary),
            ]),
            m.Text(t('অফিশিয়াল অ্যাকাউন্ট', 'Official account'), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
          ]),
        ]),
      ),
      body: Column(children: [
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _items.isEmpty
                  ? Center(child: m.Text(t('এখনো কোনো ঘোষণা নেই', 'No announcements yet'), style: TextStyle(color: Theme.of(context).hintColor)))
                  : ListView.builder(
                      controller: _sc,
                      padding: const EdgeInsets.all(14),
                      itemCount: _items.length,
                      itemBuilder: (_, i) {
                        final it = _items[i];
                        return Align(
                          alignment: Alignment.centerLeft,
                          child: GestureDetector(
                            onLongPress: Official.isAdmin.value ? () => _delete(it) : null,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
                              decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(16)),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                                _body(it, cs),
                                const SizedBox(height: 4),
                                m.Text(_when(it['created_at']), style: TextStyle(fontSize: 11, color: cs.onPrimaryContainer.withAlpha(150))),
                              ]),
                            ),
                          ),
                        );
                      },
                    ),
        ),
        SafeArea(
          top: false,
          child: ValueListenableBuilder<bool>(
            valueListenable: Official.isAdmin,
            builder: (context, admin, _) => admin
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                    child: _recording
                        ? Row(children: [
                            const Icon(Icons.fiber_manual_record, color: Colors.red, size: 14),
                            const SizedBox(width: 6),
                            m.Text('${_recSecs ~/ 60}:${(_recSecs % 60).toString().padLeft(2, '0')}'),
                            const Spacer(),
                            m.Text(t('রেকর্ড হচ্ছে... পাঠাতে চাপো', 'Recording... tap to send')),
                            const SizedBox(width: 8),
                            IconButton.filled(onPressed: _toggleRec, icon: const Icon(Icons.send)),
                          ])
                        : Row(children: [
                      PopupMenuButton<String>(
                        icon: const Icon(Icons.attach_file),
                        onSelected: _pick,
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'image', child: m.Text(t('🖼 ছবি', '🖼 Photo'))),
                          PopupMenuItem(value: 'video', child: m.Text(t('🎬 ভিডিও', '🎬 Video'))),
                          PopupMenuItem(value: 'file', child: m.Text(t('📎 ফাইল', '📎 File'))),
                        ],
                      ),
                      Expanded(
                        child: TextField(
                          controller: _c,
                          onChanged: (_) => setState(() {}),
                          minLines: 1,
                          maxLines: 5,
                          decoration: InputDecoration(
                            hintText: t('সবার জন্য ঘোষণা লেখো...', 'Write an announcement for everyone...'),
                            filled: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        onPressed: _sending ? null : (_c.text.trim().isEmpty ? _toggleRec : _send),
                        icon: _sending
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : Icon(_c.text.trim().isEmpty ? Icons.mic : Icons.send),
                      ),
                    ]),
                  )
                : Padding(
                    padding: const EdgeInsets.all(14),
                    child: m.Text(t('শুধু MyChat কর্তৃপক্ষ এখানে মেসেজ পাঠাতে পারে', 'Only the MyChat team can post here'),
                        textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).hintColor)),
                  ),
          ),
        ),
      ]),
    );
  }
}

/// লেখার ভেতরের http/https/www লিংক ট্যাপ করলে ব্রাউজারে খোলে
class _Linkified extends StatefulWidget {
  final String text;
  final TextStyle style;
  final Color linkColor;
  const _Linkified(this.text, {required this.style, required this.linkColor});

  @override
  State<_Linkified> createState() => _LinkifiedState();
}

class _LinkifiedState extends State<_Linkified> {
  final _rec = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final r in _rec) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _open(String url) async {
    try {
      final u = url.toLowerCase().startsWith('http') ? url : 'https://$url';
      await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _rec) {
      r.dispose();
    }
    _rec.clear();
    final txt = widget.text;
    final spans = <InlineSpan>[];
    var i = 0;
    for (final mt in RegExp(r'((https?://|www\.)[^\s]+)', caseSensitive: false).allMatches(txt)) {
      if (mt.start > i) spans.add(TextSpan(text: txt.substring(i, mt.start)));
      final raw = mt.group(0)!;
      final link = raw.replaceAll(RegExp(r'[.,!?)]+$'), '');
      final r = TapGestureRecognizer()..onTap = () => _open(link);
      _rec.add(r);
      spans.add(TextSpan(
          text: link, style: TextStyle(color: widget.linkColor, decoration: TextDecoration.underline), recognizer: r));
      if (link.length < raw.length) spans.add(TextSpan(text: raw.substring(link.length)));
      i = mt.end;
    }
    if (i < txt.length) spans.add(TextSpan(text: txt.substring(i)));
    return m.Text.rich(TextSpan(style: widget.style, children: spans));
  }
}

/// অফিশিয়াল ভয়েস মেসেজ প্লেয়ার (পাবলিক লিংক থেকে)
class _OfficialVoice extends StatefulWidget {
  final String url;
  final int ms;
  final Color color;
  const _OfficialVoice({required this.url, required this.ms, required this.color});
  @override
  State<_OfficialVoice> createState() => _OfficialVoiceState();
}

class _OfficialVoiceState extends State<_OfficialVoice> {
  final _p = AudioPlayer();
  bool _playing = false;
  Duration _pos = Duration.zero;
  StreamSubscription? _a, _b;

  @override
  void initState() {
    super.initState();
    _a = _p.onPositionChanged.listen((d) => mounted ? setState(() => _pos = d) : null);
    _b = _p.onPlayerComplete.listen((_) => mounted ? setState(() { _playing = false; _pos = Duration.zero; }) : null);
  }

  @override
  void dispose() {
    _a?.cancel();
    _b?.cancel();
    _p.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    if (_playing) {
      await _p.pause();
      setState(() => _playing = false);
    } else {
      await _p.play(UrlSource(widget.url));
      setState(() => _playing = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.ms > 0 ? widget.ms : 1;
    final secs = (widget.ms / 1000).round();
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(onPressed: _tap, icon: Icon(_playing ? Icons.pause_circle_filled : Icons.play_circle_fill, size: 36, color: widget.color)),
      SizedBox(width: 120, child: LinearProgressIndicator(value: (_pos.inMilliseconds / total).clamp(0.0, 1.0).toDouble())),
      const SizedBox(width: 8),
      m.Text('${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}', style: const TextStyle(fontSize: 12)),
    ]);
  }
}
