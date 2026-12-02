import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import 'i18n.dart';
import 'main.dart';
import 'widgets.dart';

/// নোটিফিকেশন মেনু: আসা রিকোয়েস্ট (গ্রহণ/বাতিল) আর পাঠানো রিকোয়েস্টের অবস্থা
class RequestsPage extends StatefulWidget {
  const RequestsPage({super.key});

  @override
  State<RequestsPage> createState() => _RequestsPageState();
}

class _RequestsPageState extends State<RequestsPage> {
  List<Map<String, dynamic>> _in = [];
  List<Map<String, dynamic>> _out = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await loadProfiles();
      final rows = await supabase
          .from('chat_requests')
          .select()
          .order('created_at', ascending: false);
      final all = List<Map<String, dynamic>>.from(rows);
      if (!mounted) return;
      setState(() {
        _in = all.where((r) => r['to_user'] == myId && r['status'] == 'pending').toList();
        _out = all.where((r) => r['from_user'] == myId).toList();
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() => _loading = false);
      _snack('$e');
    }
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: m.Text(s)));
  }

  Future<void> _accept(Map<String, dynamic> r) async {
    try {
      final cid = await supabase.rpc('accept_chat_request', params: {'rid': r['id']});
      if (!mounted) return;
      Navigator.pop(context, {
        'id': cid,
        'name': nameOf(r['from_user'] as String),
        'is_group': false,
        'other_id': r['from_user'],
      });
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _decline(Map<String, dynamic> r) async {
    try {
      await supabase.rpc('decline_chat_request', params: {'rid': r['id']});
      _load();
    } catch (e) {
      _snack('$e');
    }
  }

  Widget _head(String s) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: m.Text(s, style: Theme.of(context).textTheme.titleMedium),
      );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: appLang,
      builder: (context, _, __) => Scaffold(
        appBar: AppBar(title: m.Text(t('নোটিফিকেশন', 'Notifications'))),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  children: [
                    _head(t('চ্যাট রিকোয়েস্ট', 'Chat requests')),
                    if (_in.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: m.Text(t('কোনো নতুন রিকোয়েস্ট নেই', 'No new requests')),
                      ),
                    for (final r in _in)
                      ListTile(
                        leading: Avatar(nameOf(r['from_user'] as String),
                            uid: r['from_user'] as String),
                        title: m.Text(nameOf(r['from_user'] as String)),
                        subtitle: m.Text(t('তোমার সাথে চ্যাট করতে চায়', 'wants to chat with you')),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            icon: const Icon(Icons.close, color: Colors.red),
                            onPressed: () => _decline(r),
                          ),
                          IconButton(
                            icon: const Icon(Icons.check_circle, color: Colors.green),
                            onPressed: () => _accept(r),
                          ),
                        ]),
                      ),
                    if (_out.isNotEmpty) _head(t('পাঠানো রিকোয়েস্ট', 'Sent requests')),
                    for (final r in _out)
                      ListTile(
                        leading: Avatar(nameOf(r['to_user'] as String), uid: r['to_user'] as String),
                        title: m.Text(nameOf(r['to_user'] as String)),
                        subtitle: m.Text(r['status'] == 'accepted'
                            ? t('গ্রহণ করেছে, চ্যাট করো', 'Accepted, tap to chat')
                            : r['status'] == 'declined'
                                ? t('বাতিল করেছে', 'Declined')
                                : t('অপেক্ষায় আছে', 'Pending')),
                        onTap: r['status'] == 'accepted'
                            ? () => Navigator.pop(context, {
                                  'id': null,
                                  'name': nameOf(r['to_user'] as String),
                                  'is_group': false,
                                  'other_id': r['to_user'],
                                  'open_dm': true,
                                })
                            : null,
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}
