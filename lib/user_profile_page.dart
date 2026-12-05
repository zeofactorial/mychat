import 'app_extras.dart' show notifyPost;
import 'status_tab.dart' show CommentsSheet, reactionSet;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'chat_page.dart' show ChatPage, ImageViewPage;
import 'i18n.dart';
import 'main.dart';
import 'shapes.dart';
import 'ui_tabs.dart';
import 'widgets.dart';

String postLink(Map<String, dynamic> st) => 'mychat://post/${st['id']}';

String postShareText(Map<String, dynamic> st) {
  final txt = (st['text'] as String?) ?? '';
  final img = st['image_url'] as String?;
  return '📢 ${nameOf(st['user_id'] as String?)}${txt.isNotEmpty ? ': $txt' : ''}'
      '${img != null && img.isNotEmpty ? '\n$img' : ''}\n${postLink(st)}';
}

void _snack(BuildContext c, String s) {
  if (!c.mounted) return;
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: m.Text(s)));
}

/// চ্যাট/গ্রুপ বাছাই (পোস্ট ও মেসেজ ফরওয়ার্ডে ব্যবহার হয়)
Future<Map<String, dynamic>?> pickConversation(BuildContext context) async {
  List convs;
  try {
    convs = await supabase.rpc('my_conversations') as List;
  } catch (e) {
    _snack(context, '$e');
    return null;
  }
  if (!context.mounted) return null;
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (c) => AlertDialog(
      title: m.Text(t('কার কাছে পাঠাবে?', 'Send to')),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView(shrinkWrap: true, children: [
          for (final cv in convs)
            ListTile(
              leading: Avatar(
                  cv['is_group'] == true ? ((cv['name'] as String?) ?? '') : nameOf(cv['other_id'] as String?),
                  uid: cv['is_group'] == true ? null : cv['other_id'] as String?,
                  gid: cv['is_group'] == true ? cv['id'].toString() : null,
                  profile: false,
                  group: cv['is_group'] == true,
                  radius: 18),
              title: m.Text(cv['is_group'] == true ? ((cv['name'] as String?) ?? '') : nameOf(cv['other_id'] as String?)),
              onTap: () => Navigator.pop(c, Map<String, dynamic>.from(cv)),
            ),
        ]),
      ),
    ),
  );
}

/// পোস্ট শেয়ার: লিংক কপি, অন্য অ্যাপে শেয়ার, চ্যাটে পাঠানো, নিজের স্ট্যাটাসে
Future<void> recordShare(Map<String, dynamic> st) async {
  try {
    await supabase.from('post_shares').insert({'post_id': st['id'], 'user_id': myId});
  } catch (_) {}
}

void sharePostSheet(BuildContext context, Map<String, dynamic> st,
    {Future<void> Function()? onReshare, VoidCallback? onShared}) {
  showModalBottomSheet(
    context: context,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.link),
          title: m.Text(t('পোস্টের লিংক কপি', 'Copy post link')),
          onTap: () async {
            Navigator.pop(c);
            await Clipboard.setData(ClipboardData(text: postLink(st)));
            _snack(context, t('লিংক কপি হয়েছে', 'Link copied'));
            recordShare(st).then((_) => onShared?.call());
          },
        ),
        ListTile(
          leading: const Icon(Icons.share_outlined),
          title: m.Text(t('অন্য অ্যাপে শেয়ার', 'Share to other apps')),
          onTap: () async {
            Navigator.pop(c);
            try {
              await Share.share(postShareText(st));
              recordShare(st).then((_) => onShared?.call());
            } catch (e) {
              _snack(context, '$e');
            }
          },
        ),
        ListTile(
          leading: const Icon(Icons.send_outlined),
          title: m.Text(t('চ্যাটে পাঠাও', 'Send in chat')),
          onTap: () async {
            Navigator.pop(c);
            final pick = await pickConversation(context);
            if (pick == null) return;
            try {
              await supabase.from('messages').insert({
                'conversation_id': pick['id'],
                'user_id': myId,
                'username': myName,
                'content': postShareText(st),
              });
              _snack(context, t('পাঠানো হয়েছে', 'Sent'));
              recordShare(st).then((_) => onShared?.call());
            } catch (e) {
              _snack(context, t('পাঠানো যায়নি: $e', 'Not sent: $e'));
            }
          },
        ),
        if (onReshare != null)
          ListTile(
            leading: const Icon(Icons.repeat),
            title: m.Text(t('নিজের স্ট্যাটাসে শেয়ার', 'Share to my status')),
            onTap: () async {
              Navigator.pop(c);
              await onReshare();
              recordShare(st).then((_) => onShared?.call());
            },
          ),
        ListTile(
          leading: const Icon(Icons.copy),
          title: m.Text(t('লেখা কপি করো', 'Copy text')),
          onTap: () async {
            Navigator.pop(c);
            await Clipboard.setData(ClipboardData(text: postShareText(st)));
            _snack(context, t('কপি হয়েছে', 'Copied'));
          },
        ),
      ]),
    ),
  );
}

/// মেসেজে mychat://post/ID থাকলে "পোস্ট দেখো" বাটন দেখায়
Widget linkedText(BuildContext context, String txt, TextStyle style) {
  final pm = RegExp(r'mychat://post/([0-9a-fA-F-]{8,})').firstMatch(txt);
  if (pm == null) return m.Text(txt, style: style);
  final rest = txt.replaceAll(pm.group(0)!, '').trim();
  return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
    if (rest.isNotEmpty) m.Text(rest, style: style),
    TextButton.icon(
      style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 32)),
      onPressed: () =>
          Navigator.push(context, MaterialPageRoute(builder: (_) => PostViewPage(id: pm.group(1)!))),
      icon: const Icon(Icons.open_in_new, size: 18),
      label: m.Text(t('পোস্ট দেখো', 'Open post')),
    ),
  ]);
}

Widget _postCard(BuildContext context, Map<String, dynamic> st) {
  final img = st['image_url'] as String?;
  final txt = (st['text'] as String?) ?? '';
  return Card(
    margin: const EdgeInsets.symmetric(vertical: 6),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (img != null && img.isNotEmpty)
          GestureDetector(
            onTap: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => ImageViewPage(url: img))),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(img,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(height: 80, child: Icon(Icons.broken_image))),
            ),
          ),
        if (txt.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 8), child: m.Text(txt, style: const TextStyle(fontSize: 16))),
        const SizedBox(height: 6),
        m.Text(fmtFull(st['created_at']), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
        _PostActions(st: st),
      ]),
    ),
  );
}

// ---------------- ইউজারের প্রোফাইল + তার সব পোস্ট/স্ট্যাটাস ----------------
class UserProfilePage extends StatefulWidget {
  final String uid;
  const UserProfilePage({super.key, required this.uid});
  @override
  State<UserProfilePage> createState() => _UserProfilePageState();
}

class _UserProfilePageState extends State<UserProfilePage> {
  List<Map<String, dynamic>> _posts = [];
  bool _loading = true;
  String? _err;
  bool _sending = false;
  bool _connected = false;
  String? _reqState; // sent / pending / incoming
  bool _circled = false;
  List<String> _common = [];

  @override
  void initState() {
    super.initState();
    _load();
    _checkConn();
    _loadCircle();
    _loadCommon();
  }

  Future<void> _loadCommon() async {
    if (widget.uid == myId) return;
    try {
      final r = await supabase.rpc('common_circle', params: {'other': widget.uid});
      if (mounted) setState(() => _common = [for (final x in (r as List)) (x is Map ? x.values.first : x).toString()]);
    } catch (_) {}
  }

  Future<void> _cancelCircle() async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: m.Text(_connected ? t('সার্কেল থেকে সরাবে?', 'Remove from Circle?') : t('রিকোয়েস্ট ক্যান্সেল করবে?', 'Cancel request?')),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: m.Text(t('না', 'No'))),
                TextButton(onPressed: () => Navigator.pop(c, true), child: m.Text(t('হ্যাঁ', 'Yes'))),
              ],
            ));
    if (ok != true) return;
    try {
      await supabase.rpc('cancel_circle', params: {'other': widget.uid});
    } catch (e) {
      _snack(context, '$e');
    }
    await _loadCircle();
    await _checkConn();
    _loadCommon();
  }

  /// সরাসরি মেসেজ: কানেক্টেড হলে চ্যাট খোলে; না হলে লেখাটা মেসেজ রিকোয়েস্ট হয়ে সামনের জনের চ্যাট লিস্টে যায়
  Future<void> _directMessage() async {
    if (_connected) return _message();
    final ctrl = TextEditingController();
    final txt = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
              title: m.Text(t('মেসেজ পাঠাও', 'Send a message')),
              content: TextField(
                  controller: ctrl,
                  autofocus: true,
                  maxLines: 4,
                  minLines: 1,
                  decoration: InputDecoration(hintText: t('মেসেজ লেখো...', 'Write a message...'))),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c), child: m.Text(t('বাতিল', 'Cancel'))),
                TextButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: m.Text(t('পাঠাও', 'Send'))),
              ],
            ));
    if (txt == null || txt.isEmpty) return;
    setState(() => _sending = true);
    try {
      final res = await supabase.rpc('send_chat_request', params: {'other': widget.uid});
      if (res == 'accepted') {
        await _message();
      } else if (res == 'incoming') {
        _snack(context, t('সে তোমাকে রিকোয়েস্ট পাঠিয়েছে, চ্যাট লিস্টে গিয়ে গ্রহণ করো।', 'They already sent you a request. Accept it in your chat list.'));
      } else {
        await supabase.rpc('set_request_message', params: {'other': widget.uid, 'msg': txt});
        if (mounted) setState(() => _reqState = res as String);
        _snack(context, t('মেসেজ রিকোয়েস্ট পাঠানো হয়েছে', 'Message request sent'));
      }
    } catch (e) {
      _snack(context, '$e');
    }
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _loadCircle() async {
    try {
      final r = await supabase
          .from('circle_marks')
          .select('from_user')
          .or('and(from_user.eq.$myId,to_user.eq.${widget.uid}),and(from_user.eq.${widget.uid},to_user.eq.$myId)');
      if (mounted) setState(() => _circled = (r as List).isNotEmpty);
    } catch (_) {}
  }

  /// "সার্কেলে যোগ করো": সামনের জনের নোটিফিকেশনে রিকোয়েস্ট যায়। সে গ্রহণ করলে Circled হবে ও সরাসরি মেসেজ করা যাবে
  Future<void> _addCircle() async {
    setState(() => _sending = true);
    try {
      final res = await supabase.rpc('send_chat_request', params: {'other': widget.uid});
      if (res == 'sent' || res == 'pending' || res == 'accepted') {
        await supabase.from('circle_marks').insert({'from_user': myId, 'to_user': widget.uid});
        if (mounted) setState(() => _reqState = res == 'accepted' ? null : 'sent');
        _snack(context, t('সার্কেল রিকোয়েস্ট পাঠানো হয়েছে', 'Circle request sent'));
      } else if (res == 'incoming') {
        _snack(context, t('সে আগেই রিকোয়েস্ট পাঠিয়েছে, নোটিফিকেশনে গিয়ে গ্রহণ করো', 'They already sent you a request. Accept it in Notifications.'));
      } else {
        _snack(context, '$res');
      }
    } catch (e) {
      _snack(context, '$e');
    }
    if (mounted) setState(() => _sending = false);
  }

  /// রিকোয়েস্ট পেন্ডিং থাকলেও মেসেজের অপশন: চ্যাট খোলার চেষ্টা করে, আটকে গেলে কারণ জানায়
  Future<void> _openChat() async {
    setState(() => _sending = true);
    try {
      final cid = (await supabase.rpc('get_or_create_dm', params: {'other': widget.uid})).toString();
      if (mounted) {
        Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => ChatPage(conversationId: cid, title: nameOf(widget.uid), isGroup: false, otherId: widget.uid)));
      }
    } catch (_) {
      _snack(context, t('সে রিকোয়েস্ট গ্রহণ করলে মেসেজ করতে পারবে', 'You can message once they accept your request'));
    }
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _checkConn() async {
    if (widget.uid == myId) return;
    try {
      final convs = await supabase.rpc('my_conversations') as List;
      final c = convs.any((c) => c['is_group'] != true && c['other_id'] == widget.uid);
      String? rs;
      if (!c) {
        final rq = await supabase
            .from('chat_requests')
            .select('from_user,to_user')
            .eq('status', 'pending')
            .or('and(from_user.eq.$myId,to_user.eq.${widget.uid}),and(from_user.eq.${widget.uid},to_user.eq.$myId)');
        for (final r in rq as List) {
          rs = r['from_user'] == myId ? 'sent' : 'incoming';
        }
      }
      if (mounted) {
        setState(() {
          _connected = c;
          _reqState = rs;
        });
      }
    } catch (_) {}
  }

  Future<void> _load() async {
    try {
      final rows = await supabase
          .from('statuses')
          .select()
          .eq('user_id', widget.uid)
          .order('created_at', ascending: false)
          .limit(100);
      if (!mounted) return;
      setState(() {
        _posts = [for (final r in rows) Map<String, dynamic>.from(r)];
        _loading = false;
        _err = null;
      });
    } catch (e) {
      if (mounted) setState(() {
        _loading = false;
        _err = '$e';
      });
    }
  }

  Future<void> _message() async {
    setState(() => _sending = true);
    try {
      final convs = await supabase.rpc('my_conversations') as List;
      String? cid;
      for (final c in convs) {
        if (c['is_group'] != true && c['other_id'] == widget.uid) cid = c['id'].toString();
      }
      if (cid == null) {
        final res = await supabase.rpc('send_chat_request', params: {'other': widget.uid});
        if (res == 'accepted') {
          cid = (await supabase.rpc('get_or_create_dm', params: {'other': widget.uid})).toString();
        } else if (res == 'sent' || res == 'pending' || res == 'incoming') {
          if (mounted) setState(() => _reqState = res as String);
          _snack(context,
              res == 'incoming'
                  ? t('সে তোমাকে রিকোয়েস্ট পাঠিয়েছে, নোটিফিকেশনে গিয়ে গ্রহণ করো।', 'They already sent you a request. Accept it in Notifications.')
                  : res == 'pending'
                      ? t('রিকোয়েস্ট আগেই পাঠানো আছে, অপেক্ষা করো।', 'Request already sent, please wait.')
                      : t('রিকোয়েস্ট পাঠানো হয়েছে। গ্রহণ করলে চ্যাট করতে পারবে।', 'Request sent. You can chat once it is accepted.'));
        } else {
          _snack(context, '$res');
        }
      }
      if (cid != null && mounted) {
        Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => ChatPage(
                    conversationId: cid!, title: nameOf(widget.uid), isGroup: false, otherId: widget.uid)));
      }
    } catch (e) {
      _snack(context, '$e');
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = profiles[widget.uid];
    final name = nameOf(widget.uid);
    final sv = p?['shape'];
    final img = p?['avatar_url'] as String?;
    return Scaffold(
      appBar: AppBar(title: m.Text(name)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Center(
            child: GestureDetector(
              onTap: (img != null && img.isNotEmpty)
                  ? () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => ImageViewPage(
                              url: img, canSave: widget.uid == myId || p?['avatar_public'] == true)))
                  : null,
              child: ShapeAvatar(url: img, name: name, shape: sv is int ? sv : 5, size: 110),
            ),
          ),
          const SizedBox(height: 10),
          Center(child: m.Text(name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
          ValueListenableBuilder<Set<String>>(
            valueListenable: onlineUsers,
            builder: (context, on, _) => Center(
              child: m.Text(
                  on.contains(widget.uid)
                      ? t('অনলাইন', 'Online')
                      : '${t('শেষ দেখা', 'Last seen')}: ${fmtFull(p?['last_seen'])}',
                  style: TextStyle(color: Theme.of(context).hintColor)),
            ),
          ),
          if (widget.uid != myId) ...[
            const SizedBox(height: 14),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (_circled && _reqState != 'incoming') ...[
                OutlinedButton.icon(
                    onPressed: _sending ? null : _cancelCircle,
                    icon: Icon(_connected ? Icons.check : Icons.hourglass_top),
                    label: m.Text(_connected ? t('সার্কেলে আছে', 'Circled') : t('রিকোয়েস্ট ক্যান্সেল', 'Cancel request'))),
                const SizedBox(width: 10),
              ] else if (!_circled && _reqState != 'incoming') ...[
                OutlinedButton.icon(
                    onPressed: _sending ? null : _addCircle,
                    icon: const Icon(Icons.group_add_outlined),
                    label: m.Text(t('সার্কেলে যোগ করো', 'Add to Circle'))),
                const SizedBox(width: 10),
              ],
              FilledButton.icon(
                onPressed: _sending ? null : _directMessage,
                icon: const Icon(Icons.chat_bubble_outline),
                label: m.Text(t('মেসেজ', 'Message')),
              ),
            ]),
          ],
          if (_common.isNotEmpty) ...[
            const SizedBox(height: 14),
            m.Text(t('কমন সার্কেল (${_common.length})', 'Common circle (${_common.length})'),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final id in _common)
                InkWell(
                  borderRadius: BorderRadius.circular(30),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => UserProfilePage(uid: id))),
                  child: Avatar(nameOf(id), uid: id, radius: 22),
                ),
            ]),
          ],
          const Divider(height: 28),
          m.Text(t('পোস্ট / স্ট্যাটাস', 'Posts / Status'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          if (p?['locked'] == true && widget.uid != myId && !_connected)
            Padding(
              padding: const EdgeInsets.all(30),
              child: Column(children: [
                const Icon(Icons.lock_outline, size: 40),
                const SizedBox(height: 8),
                m.Text(t('এই প্রোফাইল লক করা। কানেক্ট হলে পোস্ট দেখতে পারবে।', 'This profile is locked. Connect to see their posts.'),
                    textAlign: TextAlign.center),
              ]),
            )
          else if (_loading)
            const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
          else if (_err != null)
            Padding(padding: const EdgeInsets.all(20), child: m.Text(_err!))
          else if (_posts.isEmpty)
            Padding(
                padding: const EdgeInsets.all(30),
                child: Center(child: m.Text(t('কোনো পোস্ট নেই', 'No posts yet'))))
          else
            for (final st in _posts) _postCard(context, st),
        ]),
      ),
    );
  }
}

// ---------------- লিংক থেকে একটা পোস্ট খোলা ----------------
class PostViewPage extends StatelessWidget {
  final String id;
  const PostViewPage({super.key, required this.id});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: m.Text(t('পোস্ট', 'Post'))),
      body: FutureBuilder<Map<String, dynamic>?>(
        future: supabase.from('statuses').select().eq('id', id).maybeSingle(),
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final st = s.data;
          if (st == null) return Center(child: m.Text(t('পোস্ট পাওয়া যায়নি (মুছে গেছে হতে পারে)', 'Post not found (maybe deleted)')));
          return ListView(padding: const EdgeInsets.all(16), children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Avatar(nameOf(st['user_id'] as String?), uid: st['user_id'] as String?, radius: 20),
              title: m.Text(nameOf(st['user_id'] as String?)),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => UserProfilePage(uid: st['user_id'] as String))),
            ),
            _postCard(context, Map<String, dynamic>.from(st)),
          ]);
        },
      ),
    );
  }
}


// ---------------- পোস্টের লাইক / কমেন্ট / শেয়ার (সংখ্যাসহ) ----------------
class _PostActions extends StatefulWidget {
  final Map<String, dynamic> st;
  const _PostActions({required this.st});

  @override
  State<_PostActions> createState() => _PostActionsState();
}

class _PostActionsState extends State<_PostActions> {
  List<Map<String, dynamic>> _reacts = [];
  int _comments = 0, _shares = 0;

  String get _id => widget.st['id'] as String;

  String? get _mine {
    for (final r in _reacts) {
      if (r['user_id'] == myId) return r['emoji'] as String?;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await supabase.from('status_reactions').select('user_id,emoji').eq('status_id', _id);
      final c = await supabase.from('status_comments').select('id').eq('status_id', _id);
      var sh = 0;
      try {
        final x = await supabase.from('post_shares').select('id').eq('post_id', _id);
        sh = (x as List).length;
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _reacts = [for (final x in r as List) Map<String, dynamic>.from(x)];
        _comments = (c as List).length;
        _shares = sh;
      });
    } catch (_) {}
  }

  Future<void> _pick(String emoji) async {
    final same = _mine == emoji;
    setState(() {
      _reacts.removeWhere((r) => r['user_id'] == myId);
      if (!same) _reacts.add({'user_id': myId, 'emoji': emoji});
    });
    try {
      if (same) {
        await supabase.from('status_reactions').delete().eq('status_id', _id).eq('user_id', myId);
      } else {
        await supabase
            .from('status_reactions')
            .upsert({'status_id': _id, 'user_id': myId, 'emoji': emoji}, onConflict: 'status_id,user_id');
        notifyPost(toUser: widget.st['user_id'] as String, kind: 'react', statusId: _id, text: emoji);
      }
    } catch (_) {
      _load();
    }
  }

  void _picker() {
    showModalBottomSheet(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            for (final e in reactionSet)
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () {
                  Navigator.pop(c);
                  _pick(e);
                },
                child: Padding(padding: const EdgeInsets.all(8), child: m.Text(e, style: const TextStyle(fontSize: 30))),
              ),
          ]),
        ),
      ),
    );
  }

  Future<void> _comment() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => CommentsSheet(statusId: _id, ownerId: widget.st['user_id'] as String),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final dense = TextButton.styleFrom(visualDensity: VisualDensity.compact);
    final cnt = <String, int>{};
    for (final r in _reacts) {
      final e = (r['emoji'] as String?) ?? '';
      if (e.isNotEmpty) cnt[e] = (cnt[e] ?? 0) + 1;
    }
    final mine = _mine;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (cnt.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(spacing: 12, children: [
            for (final e in cnt.keys) m.Text('$e ${cnt[e]}', style: const TextStyle(fontSize: 15)),
          ]),
        ),
      Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
        TextButton.icon(
          style: dense,
          onPressed: _picker,
          icon: mine != null
              ? m.Text(mine, style: const TextStyle(fontSize: 20))
              : const Icon(Icons.add_reaction_outlined, size: 20),
          label: m.Text('${_reacts.length}'),
        ),
        TextButton.icon(
          style: dense,
          onPressed: _comment,
          icon: const Icon(Icons.mode_comment_outlined, size: 20),
          label: m.Text('$_comments'),
        ),
        TextButton.icon(
          style: dense,
          onPressed: () => sharePostSheet(context, widget.st, onShared: _load),
          icon: const Icon(Icons.share_outlined, size: 20),
          label: m.Text('$_shares'),
        ),
      ]),
    ]);
  }
}
