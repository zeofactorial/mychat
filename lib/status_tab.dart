import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'backup.dart';
import 'i18n.dart';
import 'main.dart';
import 'settings_page.dart' show mimeOf;
import 'themes.dart';
import 'ui_tabs.dart';
import 'widgets.dart';

// ---------------- স্ট্যাটাস ট্যাব (ছবি + লেখা, ২৪ ঘণ্টা) ----------------
class StatusTab extends StatefulWidget {
  const StatusTab({super.key});

  @override
  State<StatusTab> createState() => _StatusTabState();
}

class _StatusTabState extends State<StatusTab> {
  final _c = TextEditingController();
  Map<String, List<Map<String, dynamic>>> _by = {}; // user_id -> statuses (পুরনো → নতুন)
  Timer? _timer;
  bool _busy = false;
  Uint8List? _bytes; // বাছাই করা ছবি (পোস্টের আগে)
  String _ext = 'jpg';

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: m.Text(s)));
  }

  Future<void> _load() async {
    if (!Backup.enabled.value) return;
    try {
      final since = DateTime.now().toUtc().subtract(const Duration(hours: 24)).toIso8601String();
      final rows = await supabase
          .from('statuses')
          .select()
          .gte('created_at', since)
          .order('created_at', ascending: true);
      final by = <String, List<Map<String, dynamic>>>{};
      for (final r in rows) {
        by.putIfAbsent(r['user_id'] as String, () => []).add(Map<String, dynamic>.from(r));
      }
      if (mounted) setState(() => _by = by);
    } catch (_) {}
  }

  Future<void> _enableBackup() async {
    setState(() => _busy = true);
    try {
      await Backup.enable();
      await _load();
    } catch (e) {
      _snack(t('ব্যাকআপ চালু হয়নি: $e', 'Could not enable backup: $e'));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pickImage() async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
      if (res == null || res.files.isEmpty) return;
      final f = res.files.first;
      final bytes = f.bytes;
      if (bytes == null) return;
      if (bytes.length > 8 * 1024 * 1024) {
        _snack(t('ছবি ৮ MB-এর বেশি হতে পারবে না', 'Image must be under 8 MB'));
        return;
      }
      var ext = (f.extension ?? 'jpg').toLowerCase();
      if (!RegExp(r'^[a-z0-9]{1,5}$').hasMatch(ext)) ext = 'jpg';
      setState(() {
        _bytes = bytes;
        _ext = ext;
      });
    } catch (e) {
      _snack(t('ছবি বাছাই করা যায়নি: $e', 'Could not pick image: $e'));
    }
  }

  // লেখা + ছবি একসাথে (বা যেকোনো একটা) পোস্ট
  Future<void> _submit([String? preset]) async {
    final text = (preset ?? _c.text).trim();
    if (text.isEmpty && _bytes == null) {
      _snack(t('লেখা বা ছবি দাও', 'Add some text or a photo'));
      return;
    }
    setState(() => _busy = true);
    try {
      String? url;
      if (_bytes != null) {
        final path = '$myId/status_${DateTime.now().millisecondsSinceEpoch}.$_ext';
        await supabase.storage
            .from('avatars')
            .uploadBinary(path, _bytes!, fileOptions: FileOptions(contentType: mimeOf(_ext)));
        url = supabase.storage.from('avatars').getPublicUrl(path);
      }
      await supabase.from('statuses').insert({'user_id': myId, 'text': text, 'image_url': url});
      if (text.isNotEmpty) {
        try {
          await supabase.from('profiles').update({'status': text}).eq('id', myId);
          profiles[myId]?['status'] = text;
        } catch (_) {}
      }
      _c.clear();
      _bytes = null;
      await _load();
      _snack(t('স্ট্যাটাস দেওয়া হয়েছে', 'Status posted'));
    } catch (e) {
      _snack(t('স্ট্যাটাস যায়নি: $e', 'Status not posted: $e'));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _deleteStatus(Map<String, dynamic> st) async {
    try {
      await supabase.from('statuses').delete().eq('id', st['id']);
      await _load();
    } catch (e) {
      _snack(t('মোছা যায়নি: $e', 'Could not delete: $e'));
    }
  }

  void _zoom(String url) {
    showDialog(
      context: context,
      builder: (_) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(children: [
          Positioned.fill(child: InteractiveViewer(child: Image.network(url, fit: BoxFit.contain))),
          SafeArea(
            child: IconButton(
              icon: const Icon(Icons.close, color: Colors.white),
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ]),
      ),
    );
  }

  // ফেসবুকের মতো ফিড কার্ড
  Widget _card(BuildContext context, Map<String, dynamic> st) {
    final uid = st['user_id'] as String;
    final img = st['image_url'] as String?;
    final txt = (st['text'] as String?) ?? '';
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(color: cardBg(context), borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
          child: Row(children: [
            Avatar(nameOf(uid), uid: uid, radius: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                m.Text(uid == myId ? t('তুমি', 'You') : nameOf(uid),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                m.Text(timeAgo(st['created_at']),
                    style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
              ]),
            ),
            if (uid == myId)
              IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _deleteStatus(st)),
          ]),
        ),
        if (txt.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(14, 0, 14, img != null ? 10 : 14),
            child: m.Text(txt, style: const TextStyle(fontSize: 16)),
          ),
        if (img != null && img.isNotEmpty)
          GestureDetector(
            onTap: () => _zoom(img),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: Image.network(img,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(
                      height: 120, child: Center(child: Icon(Icons.broken_image, size: 40)))),
            ),
          ),
      ]),
    );
  }

  void _open(String uid) {
    var items = _by[uid] ?? [];
    final legacy = (profiles[uid]?['status'] as String?) ?? '';
    if (items.isEmpty && legacy.isNotEmpty) {
      items = [{'user_id': uid, 'text': legacy, 'image_url': null, 'created_at': null}];
    }
    if (items.isEmpty) {
      _snack(t('এখনো কোনো স্ট্যাটাস নেই', 'No status yet'));
      return;
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => StatusViewer(uid: uid, items: items)))
        .then((_) => _load());
  }

  bool _has(String uid) =>
      (_by[uid]?.isNotEmpty ?? false) || ((profiles[uid]?['status'] as String?) ?? '').isNotEmpty;

  Widget _ring(BuildContext context, String uid, double radius) {
    final has = _has(uid);
    final name = nameOf(uid);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: has ? curColor.grad : null,
        border: has ? null : Border.all(color: Colors.black12, width: 2),
      ),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(shape: BoxShape.circle, color: Theme.of(context).scaffoldBackgroundColor),
        child: Avatar(name, uid: uid, radius: radius),
      ),
    );
  }

  Widget _locked(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(24), children: [
      const SizedBox(height: 60),
      Icon(Icons.lock_outline, size: 64, color: Theme.of(context).colorScheme.primary),
      const SizedBox(height: 16),
      m.Text(t('স্ট্যাটাস ব্যবহার করতে ব্যাকআপ চালু করো', 'Enable backup to use Status'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      m.Text(
          t('সবার স্ট্যাটাস দেখা, নিজের স্ট্যাটাস ও ছবি দেওয়া — সব ব্যাকআপ চালু থাকলে কাজ করবে। অ্যাপ তোমার Google Drive-এ ব্যাকআপ রাখার অনুমতি চাইবে।',
              'Viewing everyone\'s status and posting your own text/photo works once backup is on. The app will ask permission to save a backup to your Google Drive.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: Theme.of(context).hintColor)),
      const SizedBox(height: 20),
      Center(
        child: FilledButton.icon(
          onPressed: _busy ? null : _enableBackup,
          icon: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.cloud_upload_outlined),
          label: m.Text(t('ব্যাকআপ পারমিশন দাও', 'Allow backup')),
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: Backup.enabled,
      builder: (context, on, _) {
        if (!on) return _locked(context);
        return _body(context);
      },
    );
  }

  Widget _body(BuildContext context) {
    final presets = [
      t('উপলব্ধ', 'Available'),
      t('ব্যস্ত', 'Busy'),
      t('ক্লাসে', 'At school'),
      t('ঘুমাচ্ছি', 'Sleeping'),
      'Hey there! 👋',
    ];
    final others = profiles.values.where((p) => p['id'] != myId).toList()
      ..sort((a, b) {
        final ha = _has(a['id'] as String) ? 0 : 1;
        final hb = _has(b['id'] as String) ? 0 : 1;
        if (ha != hb) return ha - hb;
        return ((a['username'] as String?) ?? '').compareTo((b['username'] as String?) ?? '');
      });
    final feed = <Map<String, dynamic>>[for (final l in _by.values) ...l]
      ..sort((a, b) => b['created_at'].toString().compareTo(a['created_at'].toString()));
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: m.Text(t('স্ট্যাটাস', 'Status'),
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          ),
          // ---- কী ভাবছ? লেখা + ছবি একসাথে ----
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: cardBg(context), borderRadius: BorderRadius.circular(20)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _ring(context, myId, 22),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _c,
                    minLines: 1,
                    maxLines: 5,
                    decoration: InputDecoration(
                      hintText: t('তোমার মনে কী চলছে?', "What's on your mind?"),
                      border: InputBorder.none,
                    ),
                  ),
                ),
              ]),
              if (_bytes != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Stack(children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.memory(_bytes!, width: double.infinity, height: 200, fit: BoxFit.cover),
                    ),
                    Positioned(
                      top: 6,
                      right: 6,
                      child: CircleAvatar(
                        radius: 16,
                        backgroundColor: Colors.black54,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          icon: const Icon(Icons.close, size: 18, color: Colors.white),
                          onPressed: () => setState(() => _bytes = null),
                        ),
                      ),
                    ),
                  ]),
                ),
              const SizedBox(height: 8),
              Row(children: [
                TextButton.icon(
                  onPressed: _busy ? null : _pickImage,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: m.Text(t('ছবি', 'Photo')),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _submit(),
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.send, size: 18),
                  label: m.Text(t('পোস্ট', 'Post')),
                ),
              ]),
              Wrap(spacing: 8, children: [
                for (final p in presets)
                  ActionChip(label: m.Text(p), onPressed: _busy ? null : () => _submit(p)),
              ]),
            ]),
          ),
          // ---- সাজেশন: অ্যাপে লগইন করা সবাই ----
          if (others.isNotEmpty) ...[
            const SizedBox(height: 16),
            m.Text(t('সাজেশন', 'Suggestions'), style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SizedBox(
              height: 92,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: others.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, i) {
                  final uid = others[i]['id'] as String;
                  return GestureDetector(
                    onTap: () => _open(uid),
                    child: SizedBox(
                      width: 64,
                      child: Column(children: [
                        _ring(context, uid, 24),
                        const SizedBox(height: 4),
                        m.Text(nameOf(uid),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                      ]),
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 12),
          // ---- ফিড: স্ক্রল করলেই সবার স্ট্যাটাস ----
          if (feed.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: m.Text(t('এখনো কেউ স্ট্যাটাস দেয়নি।', 'No one has posted a status yet.'),
                    style: TextStyle(color: Theme.of(context).hintColor)),
              ),
            ),
          for (final st in feed) _card(context, st),
        ],
      ),
    );
  }
}

String timeAgo(dynamic iso) {
  if (iso == null) return '';
  final d = DateTime.now().difference(DateTime.parse(iso.toString()).toLocal());
  if (d.inMinutes < 1) return t('এইমাত্র', 'now');
  if (d.inMinutes < 60) return '${d.inMinutes}m';
  return '${d.inHours}h';
}

// ---------------- স্ট্যাটাস ভিউয়ার ----------------
class StatusViewer extends StatefulWidget {
  final String uid;
  final List<Map<String, dynamic>> items;
  const StatusViewer({super.key, required this.uid, required this.items});

  @override
  State<StatusViewer> createState() => _StatusViewerState();
}

class _StatusViewerState extends State<StatusViewer> {
  final _pc = PageController();
  int _i = 0;
  late final List<Map<String, dynamic>> _items = [...widget.items];

  Future<void> _delete() async {
    final it = _items[_i];
    if (it['id'] == null) return;
    try {
      await supabase.from('statuses').delete().eq('id', it['id']);
      _items.removeAt(_i);
      if (_items.isEmpty) {
        if (mounted) Navigator.pop(context);
        return;
      }
      if (_i >= _items.length) _i = _items.length - 1;
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: m.Text(t('মোছা যায়নি: $e', 'Could not delete: $e'))));
      }
    }
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mine = widget.uid == myId;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Row(children: [
          Avatar(nameOf(widget.uid), uid: widget.uid, radius: 16),
          const SizedBox(width: 10),
          Expanded(
            child: m.Text(mine ? t('আমার স্ট্যাটাস', 'My status') : nameOf(widget.uid),
                style: const TextStyle(fontSize: 16, color: Colors.white)),
          ),
          m.Text('${_i + 1}/${_items.length}', style: const TextStyle(fontSize: 13, color: Colors.white70)),
        ]),
        actions: [if (mine) IconButton(icon: const Icon(Icons.delete_outline), onPressed: _delete)],
      ),
      body: PageView.builder(
        controller: _pc,
        itemCount: _items.length,
        onPageChanged: (v) => setState(() => _i = v),
        itemBuilder: (context, i) {
          final it = _items[i];
          final img = it['image_url'] as String?;
          final txt = (it['text'] as String?) ?? '';
          if (img != null && img.isNotEmpty) {
            return Stack(fit: StackFit.expand, children: [
              InteractiveViewer(
                child: Image.network(img,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) =>
                        const Center(child: Icon(Icons.broken_image, color: Colors.white54, size: 60))),
              ),
              if (txt.isNotEmpty)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    color: Colors.black54,
                    padding: const EdgeInsets.all(16),
                    child: m.Text(txt, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16)),
                  ),
                ),
            ]);
          }
          return Container(
            decoration: BoxDecoration(gradient: curColor.grad),
            alignment: Alignment.center,
            padding: const EdgeInsets.all(28),
            child: m.Text(txt,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w600)),
          );
        },
      ),
    );
  }
}
