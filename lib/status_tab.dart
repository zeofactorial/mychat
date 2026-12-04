import 'app_extras.dart' show notifyPost;
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart' as m show Text;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'backup.dart';
import 'chat_page.dart' show ImageViewPage, saveImageUrl;
import 'i18n.dart';
import 'main.dart';
import 'settings_page.dart' show mimeOf;
import 'themes.dart';
import 'ui_tabs.dart';
import 'user_profile_page.dart';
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
  Map<String, List<Map<String, dynamic>>> _reacts = {}; // status_id -> reactions
  Map<String, int> _cc = {}; // status_id -> comment count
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

  final Map<String, Map<String, dynamic>> _feed = {}; // সব পোস্ট (id -> পোস্ট)
  bool _more = true, _loadingMore = false;

  List<Map<String, dynamic>> get _feedList => _feed.values.toList()
    ..sort((a, b) => b['created_at'].toString().compareTo(a['created_at'].toString()));

  // রিঅ্যাকশন ও কমেন্টের সংখ্যা আনা (৪০টা করে)
  Future<void> _extras(List<String> ids, Map<String, List<Map<String, dynamic>>> reacts, Map<String, int> cc) async {
    for (final id in ids) {
      reacts[id] = [];
      cc[id] = 0;
    }
    for (var i = 0; i < ids.length; i += 40) {
      final part = ids.sublist(i, i + 40 > ids.length ? ids.length : i + 40);
      try {
        final rr = await supabase.from('status_reactions').select('status_id,user_id,emoji').inFilter('status_id', part);
        for (final r in rr) {
          reacts.putIfAbsent(r['status_id'] as String, () => []).add(Map<String, dynamic>.from(r));
        }
      } catch (_) {}
      try {
        final cr = await supabase.from('status_comments').select('status_id').inFilter('status_id', part);
        for (final r in cr) {
          final k = r['status_id'] as String;
          cc[k] = (cc[k] ?? 0) + 1;
        }
      } catch (_) {}
    }
  }

  /// older=false: নতুন পোস্ট আনো (ওপরে), older=true: আরও ২০টা পুরনো পোস্ট আনো
  Future<void> _fetchFeed({bool older = false}) async {
    if (older && (_loadingMore || !_more)) return;
    if (older && mounted) setState(() => _loadingMore = true);
    try {
      final list = _feedList;
      var q = supabase.from('statuses').select();
      if (list.isNotEmpty) {
        q = older ? q.lt('created_at', list.last['created_at']) : q.gt('created_at', list.first['created_at']);
      }
      final rows = await q.order('created_at', ascending: false).limit(20);
      final reacts = <String, List<Map<String, dynamic>>>{};
      final cc = <String, int>{};
      await _extras([for (final r in rows) r['id'] as String], reacts, cc);
      if (!mounted) return;
      setState(() {
        for (final r in rows) {
          _feed[r['id'] as String] = Map<String, dynamic>.from(r);
        }
        _reacts = {..._reacts, ...reacts};
        _cc = {..._cc, ...cc};
        if ((older || list.isEmpty) && rows.length < 20) _more = false;
      });
    } catch (_) {}
    if (older && mounted) setState(() => _loadingMore = false);
  }

  Future<void> _load() async {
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
      final live = <String>{for (final r in rows) r['id'] as String};
      final reacts = <String, List<Map<String, dynamic>>>{};
      final cc = <String, int>{};
      await _extras(live.toList(), reacts, cc);
      if (mounted) {
        setState(() {
          _by = by;
          _reacts = {..._reacts, ...reacts};
          _cc = {..._cc, ...cc};
          // ২৪ ঘণ্টার মধ্যের যে পোস্ট সার্ভারে আর নেই, সেটা মোছা হয়েছে
          _feed.removeWhere((id, r) => !live.contains(id) && r['created_at'].toString().compareTo(since) >= 0);
        });
      }
    } catch (_) {}
    await _fetchFeed();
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
      if (mounted) setState(() => _feed.remove(st['id']));
      await _load();
    } catch (e) {
      _snack(t('মোছা যায়নি: $e', 'Could not delete: $e'));
    }
  }

  void _zoom(String url) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => ImageViewPage(url: url)));
  }

  Future<void> _react(Map<String, dynamic> st, String emoji) async {
    final id = st['id'] as String;
    final list = [...(_reacts[id] ?? <Map<String, dynamic>>[])];
    final i = list.indexWhere((r) => r['user_id'] == myId);
    final same = i >= 0 && list[i]['emoji'] == emoji;
    if (i >= 0) list.removeAt(i);
    if (!same) list.add({'status_id': id, 'user_id': myId, 'emoji': emoji});
    setState(() => _reacts[id] = list);
    try {
      if (same) {
        await supabase.from('status_reactions').delete().eq('status_id', id).eq('user_id', myId);
      } else {
        await supabase
            .from('status_reactions')
            .upsert({'status_id': id, 'user_id': myId, 'emoji': emoji}, onConflict: 'status_id,user_id');
        notifyPost(toUser: st['user_id'] as String, kind: 'react', statusId: id, text: emoji);
      }
    } catch (e) {
      _snack(t('রিঅ্যাক্ট হয়নি: $e', 'Reaction failed: $e'));
      _load();
    }
  }

  void _showReactors(Map<String, dynamic> st) {
    final list = _reacts[st['id']] ?? [];
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final r in list)
            ListTile(
              leading: Avatar(nameOf(r['user_id'] as String), uid: r['user_id'] as String, radius: 18),
              title: m.Text(r['user_id'] == myId ? t('তুমি', 'You') : nameOf(r['user_id'] as String)),
              trailing: m.Text(r['emoji'] as String, style: const TextStyle(fontSize: 24)),
            ),
        ]),
      ),
    );
  }

  Future<void> _openComments(Map<String, dynamic> st) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => CommentsSheet(statusId: st['id'] as String, ownerId: st['user_id'] as String),
    );
    _load();
  }

  String _shareText(Map<String, dynamic> st) {
    final txt = (st['text'] as String?) ?? '';
    final img = st['image_url'] as String?;
    return '📢 ${nameOf(st['user_id'] as String)}${txt.isNotEmpty ? ': $txt' : ''}${img != null && img.isNotEmpty ? '\n$img' : ''}';
  }

  void _share(Map<String, dynamic> st) {
    sharePostSheet(context, st, onReshare: () async {
      try {
        await supabase.from('statuses').insert({
          'user_id': myId,
          'text': '🔁 ${nameOf(st['user_id'] as String)}: ${(st['text'] as String?) ?? ''}'.trim(),
          'image_url': st['image_url'],
        });
        await _load();
        _snack(t('শেয়ার হয়েছে', 'Shared'));
      } catch (e) {
        _snack(t('শেয়ার হয়নি: $e', 'Share failed: $e'));
      }
    });
  }

  Widget _card(BuildContext context, Map<String, dynamic> st) {
    final id = st['id'] as String;
    return _StatusCard(
      key: ValueKey(id),
      st: st,
      reacts: _reacts[id] ?? const [],
      comments: _cc[id] ?? 0,
      onReact: (e) => _react(st, e),
      onComments: () => _openComments(st),
      onShare: () => _share(st),
      onDelete: () => _deleteStatus(st),
      onZoom: _zoom,
      onReactors: () => _showReactors(st),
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
        child: Avatar(name, uid: uid, radius: radius, profile: false),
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
    return _body(context);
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
    final feed = _feedList;
    return RefreshIndicator(
      onRefresh: _load,
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          if (n.depth == 0 && n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 500) {
            Future.microtask(() => _fetchFeed(older: true));
          }
          return false;
        },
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
                    onTap: () => Navigator.push(context,
                        MaterialPageRoute(builder: (_) => UserProfilePage(uid: uid))),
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
          if (feed.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: m.Text(t('সব পোস্ট', 'All posts'), style: Theme.of(context).textTheme.titleMedium),
            ),
          for (final st in feed) _card(context, st),
          if (_loadingMore)
            const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          if (!_loadingMore && _more && feed.isNotEmpty)
            Center(
              child: TextButton(
                onPressed: () => _fetchFeed(older: true),
                child: m.Text(t('আরও পুরনো পোস্ট', 'Load older posts')),
              ),
            ),
          if (!_more && feed.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: m.Text(t('সব পোস্ট দেখা হয়ে গেছে', "You've seen all posts"),
                    style: TextStyle(color: Theme.of(context).hintColor)),
              ),
            ),
        ],
      ),
    ),
    );
  }
}

String timeAgo(dynamic iso) {
  if (iso == null) return '';
  final d = DateTime.now().difference(DateTime.parse(iso.toString()).toLocal());
  if (d.inMinutes < 1) return t('এইমাত্র', 'now');
  if (d.inMinutes < 60) return '${d.inMinutes}m';
  if (d.inHours < 24) return '${d.inHours}h';
  if (d.inDays < 7) return '${d.inDays}d';
  final x = DateTime.parse(iso.toString()).toLocal();
  return '${x.day}/${x.month}/${x.year}';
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
        actions: [
          if ((_items[_i]['image_url'] as String?)?.isNotEmpty == true)
            IconButton(
              tooltip: t('সেভ করো', 'Save'),
              icon: const Icon(Icons.download),
              onPressed: () => saveImageUrl(context, _items[_i]['image_url'] as String),
            ),
          if (mine) IconButton(icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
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

// ---------------- ফিড কার্ড: রিঅ্যাক্ট (বার্স্ট অ্যানিমেশন), কমেন্ট, শেয়ার ----------------
const reactionSet = ['🧊', '⚡', '👑', '😎', '💀'];
const _reactionLabel = ['Cold', 'Aura', 'Peak', 'Vibe', 'Dead'];

class _StatusCard extends StatefulWidget {
  final Map<String, dynamic> st;
  final List<Map<String, dynamic>> reacts;
  final int comments;
  final void Function(String) onReact;
  final VoidCallback onComments, onShare, onDelete, onReactors;
  final void Function(String) onZoom;
  const _StatusCard({
    super.key,
    required this.st,
    required this.reacts,
    required this.comments,
    required this.onReact,
    required this.onComments,
    required this.onShare,
    required this.onDelete,
    required this.onZoom,
    required this.onReactors,
  });

  @override
  State<_StatusCard> createState() => _StatusCardState();
}

class _StatusCardState extends State<_StatusCard> {
  bool _tray = false;
  String? _burst;
  int _burstKey = 0;

  String? get _mine {
    for (final r in widget.reacts) {
      if (r['user_id'] == myId) return r['emoji'] as String;
    }
    return null;
  }

  void _pick(String e) {
    final removing = _mine == e;
    setState(() {
      _tray = false;
      if (!removing) {
        _burst = e;
        _burstKey++;
      }
    });
    widget.onReact(e);
  }

  Widget _burstLayer() {
    final e = _burst!;
    return Positioned.fill(
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          key: ValueKey(_burstKey),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 1200),
          onEnd: () {
            if (mounted) setState(() => _burst = null);
          },
          builder: (context, p, _) => Stack(children: [
            for (var i = 0; i < 9; i++)
              Align(
                alignment: Alignment(
                  -0.85 + i * 0.21 + math.sin(p * 6 + i) * 0.05,
                  0.95 - p * (1.5 + (i % 3) * 0.25),
                ),
                child: Opacity(
                  opacity: (1 - p * p).clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: 0.7 + p * 0.9 + (i % 3) * 0.15,
                    child: m.Text(e, style: const TextStyle(fontSize: 30)),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _trayRow() {
    final mine = _mine;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(30),
          boxShadow: const [BoxShadow(blurRadius: 8, color: Colors.black26)],
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          for (var i = 0; i < reactionSet.length; i++)
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: Duration(milliseconds: 300 + i * 70),
              curve: Curves.elasticOut,
              builder: (context, v, child) => Transform.scale(scale: v, child: child),
              child: GestureDetector(
                onTap: () => _pick(reactionSet[i]),
                child: Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: mine == reactionSet[i]
                        ? Theme.of(context).colorScheme.primaryContainer
                        : Colors.transparent,
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    m.Text(reactionSet[i], style: const TextStyle(fontSize: 28)),
                    m.Text(_reactionLabel[i], style: const TextStyle(fontSize: 11)),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    final uid = st['user_id'] as String;
    final img = st['image_url'] as String?;
    final txt = (st['text'] as String?) ?? '';
    final mine = _mine;
    final counts = <String, int>{};
    for (final r in widget.reacts) {
      counts[r['emoji'] as String] = (counts[r['emoji'] as String] ?? 0) + 1;
    }
    final top = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final hint = Theme.of(context).hintColor;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(color: cardBg(context), borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
            child: Row(children: [
              Avatar(nameOf(uid), uid: uid, radius: 20),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: () => Navigator.push(
                      context, MaterialPageRoute(builder: (_) => UserProfilePage(uid: uid))),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    m.Text(uid == myId ? t('তুমি', 'You') : nameOf(uid),
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    m.Text(timeAgo(st['created_at']), style: TextStyle(fontSize: 12, color: hint)),
                  ]),
                ),
              ),
              if (uid == myId) IconButton(icon: const Icon(Icons.delete_outline), onPressed: widget.onDelete),
            ]),
          ),
          if (txt.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(14, 0, 14, img != null ? 10 : 12),
              child: m.Text(txt, style: const TextStyle(fontSize: 16)),
            ),
          if (img != null && img.isNotEmpty)
            GestureDetector(
              onTap: () => widget.onZoom(img),
              onDoubleTap: () => _pick('🧊'), // ডাবল ট্যাপে Cold 🧊
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: Image.network(img,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        const SizedBox(height: 120, child: Center(child: Icon(Icons.broken_image, size: 40)))),
              ),
            ),
          // সারাংশ: রিঅ্যাকশন + কমেন্ট সংখ্যা
          if (widget.reacts.isNotEmpty || widget.comments > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Row(children: [
                if (widget.reacts.isNotEmpty)
                  GestureDetector(
                    onTap: widget.onReactors,
                    child: Row(children: [
                      for (final e in top.take(3)) m.Text(e.key, style: const TextStyle(fontSize: 16)),
                      const SizedBox(width: 4),
                      m.Text('${widget.reacts.length}', style: TextStyle(color: hint)),
                    ]),
                  ),
                const Spacer(),
                if (widget.comments > 0)
                  GestureDetector(
                    onTap: widget.onComments,
                    child: m.Text(t('${widget.comments}টি কমেন্ট', '${widget.comments} comments'),
                        style: TextStyle(color: hint, fontSize: 13)),
                  ),
              ]),
            ),
          const Divider(height: 14),
          if (_tray) _trayRow(),
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            IconButton(
              onPressed: () => setState(() => _tray = !_tray),
              icon: m.Text(mine ?? '🤍', style: const TextStyle(fontSize: 22)),
            ),
            IconButton(
              onPressed: widget.onComments,
              icon: const Icon(Icons.mode_comment_outlined, size: 22),
            ),
            IconButton(
              onPressed: widget.onShare,
              icon: const Icon(Icons.share_outlined, size: 22),
            ),
          ]),
          const SizedBox(height: 4),
        ]),
        if (_burst != null) _burstLayer(),
      ]),
    );
  }
}

// ---------------- কমেন্ট শিট ----------------
class CommentsSheet extends StatefulWidget {
  final String statusId, ownerId;
  const CommentsSheet({required this.statusId, required this.ownerId});

  @override
  State<CommentsSheet> createState() => CommentsSheetState();
}

class CommentsSheetState extends State<CommentsSheet> {
  final _c = TextEditingController();
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  bool _sending = false;
  Map<String, dynamic>? _replyTo; // যে কমেন্টে রিপ্লাই হচ্ছে
  String? _editingId; // যে কমেন্ট এডিট হচ্ছে

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await supabase
          .from('status_comments')
          .select()
          .eq('status_id', widget.statusId)
          .order('created_at', ascending: true);
      if (mounted) {
        setState(() {
          _rows = [for (final r in rows) Map<String, dynamic>.from(r)];
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    final txt = _c.text.trim();
    if (txt.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      if (_editingId != null) {
        await supabase.from('status_comments').update({'text': txt}).eq('id', _editingId!);
        _c.clear();
        _editingId = null;
        await _load();
        if (mounted) setState(() => _sending = false);
        return;
      }
      await supabase.from('status_comments').insert({
        'status_id': widget.statusId,
        'user_id': myId,
        'text': txt,
        if (_replyTo != null) 'parent_id': (_replyTo!['parent_id'] ?? _replyTo!['id']).toString(),
      });
      notifyPost(toUser: widget.ownerId, kind: 'comment', statusId: widget.statusId, text: txt);
      final rt = _replyTo?['user_id'] as String?;
      if (rt != null && rt != widget.ownerId) {
        notifyPost(toUser: rt, kind: 'reply', statusId: widget.statusId, text: txt);
      }
      _c.clear();
      _replyTo = null;
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: m.Text(t('কমেন্ট যায়নি: $e', 'Comment failed: $e'))));
      }
    }
    if (mounted) setState(() => _sending = false);
  }

  void _startReply(Map<String, dynamic> r) {
    setState(() {
      _replyTo = r;
      _editingId = null;
    });
    _c.text = '@${nameOf(r['user_id'] as String)} ';
    _c.selection = TextSelection.collapsed(offset: _c.text.length);
  }

  // কমেন্টে চেপে ধরলে: রিপ্লাই / এডিট / কপি / ডিলিট
  void _menu(Map<String, dynamic> r) {
    final mine = (r['user_id'] as String) == myId;
    final canDel = mine || widget.ownerId == myId;
    showModalBottomSheet(
      context: context,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.reply),
            title: m.Text(t('রিপ্লাই', 'Reply')),
            onTap: () {
              Navigator.pop(s);
              _startReply(r);
            },
          ),
          if (mine)
            ListTile(
              leading: const Icon(Icons.edit),
              title: m.Text(t('এডিট', 'Edit')),
              onTap: () {
                Navigator.pop(s);
                setState(() {
                  _editingId = r['id'].toString();
                  _replyTo = null;
                });
                _c.text = (r['text'] as String?) ?? '';
                _c.selection = TextSelection.collapsed(offset: _c.text.length);
              },
            ),
          ListTile(
            leading: const Icon(Icons.copy),
            title: m.Text(t('কপি', 'Copy')),
            onTap: () {
              Navigator.pop(s);
              Clipboard.setData(ClipboardData(text: (r['text'] as String?) ?? ''));
            },
          ),
          if (canDel)
            ListTile(
              leading: const Icon(Icons.delete, color: Colors.red),
              title: m.Text(t('ডিলিট', 'Delete'), style: const TextStyle(color: Colors.red)),
              onTap: () {
                Navigator.pop(s);
                _del(r);
              },
            ),
        ]),
      ),
    );
  }

  // মূল কমেন্ট, তার নিচে তার রিপ্লাইগুলো
  List<Map<String, dynamic>> _flat() {
    final ids = {for (final r in _rows) r['id'].toString()};
    final tops = _rows.where((r) => r['parent_id'] == null || !ids.contains(r['parent_id'].toString()));
    final out = <Map<String, dynamic>>[];
    for (final tp in tops) {
      out.add(tp);
      out.addAll(_rows.where((r) => r['parent_id']?.toString() == tp['id'].toString()));
    }
    return out;
  }

  Future<void> _del(Map<String, dynamic> r) async {
    try {
      await supabase.from('status_comments').delete().eq('parent_id', r['id'].toString()).then((_) {}, onError: (_) {});
      await supabase.from('status_comments').delete().eq('id', r['id']);
      await _load();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: m.Text(t('কমেন্ট', 'Comments'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _rows.isEmpty
                    ? Center(
                        child: m.Text(t('প্রথম কমেন্টটা তুমি করো!', 'Be the first to comment!'),
                            style: TextStyle(color: Theme.of(context).hintColor)))
                    : ListView.builder(
                        itemCount: _flat().length,
                        itemBuilder: (context, i) {
                          final r = _flat()[i];
                          final u = r['user_id'] as String;
                          final isReply = r['parent_id'] != null;
                          return ListTile(
                            contentPadding: EdgeInsets.only(left: isReply ? 56 : 16, right: 8),
                            leading: Avatar(nameOf(u), uid: u, radius: isReply ? 14 : 18),
                            title: GestureDetector(
                              onTap: () => Navigator.push(
                                  context, MaterialPageRoute(builder: (_) => UserProfilePage(uid: u))),
                              child: m.Text(u == myId ? t('তুমি', 'You') : nameOf(u),
                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                            ),
                            subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              m.Text((r['text'] as String?) ?? ''),
                              GestureDetector(
                                onTap: () {
                                  setState(() => _replyTo = r);
                                  _c.text = '@${nameOf(u)} ';
                                  _c.selection = TextSelection.collapsed(offset: _c.text.length);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 4),
                                  child: m.Text(t('রিপ্লাই', 'Reply'),
                                      style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor, fontWeight: FontWeight.w600)),
                                ),
                              ),
                            ]),
                            onLongPress: () => _menu(r),
                          );
                        },
                      ),
          ),
          if (_editingId != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
              child: Row(children: [
                Expanded(
                    child: m.Text(t('কমেন্ট এডিট করছ', 'Editing comment'),
                        style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor))),
                IconButton(
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: () => setState(() {
                          _editingId = null;
                          _c.clear();
                        })),
              ]),
            ),
          if (_replyTo != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
              child: Row(children: [
                Expanded(
                    child: m.Text('${t('রিপ্লাই দিচ্ছ', 'Replying to')}: ${nameOf(_replyTo!['user_id'] as String)}',
                        style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor))),
                IconButton(
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: () => setState(() {
                          _replyTo = null;
                          _c.clear();
                        })),
              ]),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 8, 12),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _c,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: t('কমেন্ট লেখো...', 'Write a comment...'),
                    filled: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                ),
              ),
              IconButton.filled(
                onPressed: _sending ? null : _send,
                icon: const Icon(Icons.send),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
