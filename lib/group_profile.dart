import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'i18n.dart';
import 'main.dart';
import 'settings_page.dart' show mimeOf;
import 'shapes.dart';
import 'user_profile_page.dart';
import 'widgets.dart';

/// গ্রুপ id -> {avatar_url, shape}
final Map<String, Map<String, dynamic>> groupMeta = {};
final ValueNotifier<int> groupMetaTick = ValueNotifier<int>(0);

Future<void> loadGroupMeta() async {
  try {
    final rows = await supabase.rpc('get_group_meta') as List;
    groupMeta
      ..clear()
      ..addEntries([for (final r in rows) MapEntry(r['id'].toString(), Map<String, dynamic>.from(r))]);
    groupMetaTick.value++;
  } catch (_) {}
}

class GroupProfilePage extends StatefulWidget {
  final String gid, title;
  final List<String> memberIds;
  const GroupProfilePage({super.key, required this.gid, required this.title, required this.memberIds});
  @override
  State<GroupProfilePage> createState() => _GroupProfilePageState();
}

class _GroupProfilePageState extends State<GroupProfilePage> {
  bool _busy = false;

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: m.Text(s)));
  }

  Future<void> _save({String? url, int? shape}) async {
    await supabase.rpc('set_group_meta', params: {'cid': widget.gid, 'av': url, 'sh': shape});
    final cur = groupMeta[widget.gid] ?? {'id': widget.gid};
    if (url != null) cur['avatar_url'] = url;
    if (shape != null) cur['shape'] = shape;
    groupMeta[widget.gid] = cur;
    groupMetaTick.value++;
  }

  Future<void> _pickPhoto() async {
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
      setState(() => _busy = true);
      var ext = (f.extension ?? 'jpg').toLowerCase();
      if (!RegExp(r'^[a-z0-9]{1,5}$').hasMatch(ext)) ext = 'jpg';
      final path = '$myId/group_${widget.gid}_${DateTime.now().millisecondsSinceEpoch}.$ext';
      await supabase.storage
          .from('avatars')
          .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mimeOf(ext)));
      await _save(url: supabase.storage.from('avatars').getPublicUrl(path));
      _snack(t('গ্রুপের ছবি বদলানো হয়েছে', 'Group photo updated'));
    } catch (e) {
      _snack(t('সেভ হয়নি: $e', 'Not saved: $e'));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pickShape(int i) async {
    try {
      await _save(shape: i);
    } catch (e) {
      _snack(t('সেভ হয়নি: $e', 'Not saved: $e'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: m.Text(widget.title)),
      body: ValueListenableBuilder<int>(
        valueListenable: groupMetaTick,
        builder: (context, _, __) {
          final meta = groupMeta[widget.gid];
          final img = meta?['avatar_url'] as String?;
          final sv = meta?['shape'];
          final cur = sv is int ? sv : 5;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Center(child: ShapeAvatar(url: img, name: widget.title, shape: cur, size: 110)),
            const SizedBox(height: 10),
            Center(child: m.Text(widget.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
            Center(child: m.Text('${widget.memberIds.length} ${t('মেম্বার', 'members')}')),
            const SizedBox(height: 12),
            Center(
              child: FilledButton.icon(
                onPressed: _busy ? null : _pickPhoto,
                icon: const Icon(Icons.photo_camera_outlined),
                label: m.Text(_busy ? t('আপলোড হচ্ছে...', 'Uploading...') : t('গ্রুপের ছবি বদলাও', 'Change group photo')),
              ),
            ),
            const SizedBox(height: 18),
            m.Text(t('ছবির আকৃতি', 'Photo shape'), style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (var i = 0; i < shapes.length; i++)
                GestureDetector(
                  onTap: () => _pickShape(i),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: i == cur ? Theme.of(context).colorScheme.primary : Colors.transparent, width: 2)),
                    child: Column(children: [
                      ShapeAvatar(url: img, name: widget.title, shape: i, size: 56),
                      m.Text(shapes[i].name, style: const TextStyle(fontSize: 10)),
                    ]),
                  ),
                ),
            ]),
            const Divider(height: 30),
            m.Text(t('মেম্বার', 'Members'), style: const TextStyle(fontWeight: FontWeight.w600)),
            ValueListenableBuilder<Set<String>>(
              valueListenable: onlineUsers,
              builder: (context, on, _) => Column(children: [
                for (final id in widget.memberIds)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Avatar(nameOf(id), uid: id, radius: 18, online: on.contains(id)),
                    title: m.Text(id == myId ? '${nameOf(id)} (${t('আমি', 'me')})' : nameOf(id)),
                    subtitle: m.Text(on.contains(id)
                        ? t('অনলাইন', 'Online')
                        : '${t('শেষ দেখা', 'Last seen')}: ${fmtFull(profiles[id]?['last_seen'])}'),
                    onTap: () => Navigator.push(
                        context, MaterialPageRoute(builder: (_) => UserProfilePage(uid: id))),
                  ),
              ]),
            ),
          ]);
        },
      ),
    );
  }
}
