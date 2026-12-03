import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import 'i18n.dart';
import 'main.dart';
import 'user_profile_page.dart';
import 'widgets.dart';

// হুবহু ইউজারনেম লিখে খুঁজলে শুধু সেই একজনকেই দেখাবে
class UserSearchPage extends StatefulWidget {
  const UserSearchPage({super.key});

  @override
  State<UserSearchPage> createState() => _UserSearchPageState();
}

class _UserSearchPageState extends State<UserSearchPage> {
  final _q = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  bool _searched = false;

  @override
  void initState() {
    super.initState();
    loadProfiles().then((_) {
      if (mounted) setState(() {});
    }).catchError((_) {});
  }

  void _search() {
    final q = _q.text.trim().replaceAll('@', '').toLowerCase();
    if (q.isEmpty) {
      setState(() {
        _results = [];
        _searched = false;
      });
      return;
    }
    final r = profiles.values
        .where((p) => p['id'] != myId && ((p['username'] as String?) ?? '').toLowerCase().contains(q))
        .toList();
    // যার নাম শুরুতে মেলে সে আগে
    r.sort((a, b) {
      final sa = (a['username'] as String).toLowerCase().startsWith(q) ? 0 : 1;
      final sb = (b['username'] as String).toLowerCase().startsWith(q) ? 0 : 1;
      return sa != sb ? sa.compareTo(sb) : (a['username'] as String).compareTo(b['username'] as String);
    });
    setState(() {
      _results = r.take(30).toList();
      _searched = true;
    });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: appLang,
      builder: (context, _, __) => Scaffold(
        appBar: AppBar(title: m.Text(t('ইউজারনেম খোঁজো', 'Find a username'))),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                controller: _q,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: (_) => _search(),
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: t('ইউজারনেমের একটু অংশ লেখো', 'Type part of a username'),
                  prefixText: '@',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                      icon: const Icon(Icons.search), onPressed: _search),
                ),
              ),
              const SizedBox(height: 16),
              for (final p in _results)
                Card(
                  child: ListTile(
                    leading: Avatar(p['username'] as String, uid: p['id'] as String),
                    title: m.Text(p['username'] as String),
                    subtitle: m.Text(t('প্রোফাইল দেখতে চাপো', 'Tap to view profile')),
                    trailing: IconButton(
                        tooltip: t('চ্যাট / রিকোয়েস্ট', 'Chat / request'),
                        icon: const Icon(Icons.chat),
                        onPressed: () => Navigator.pop(context, p['id'] as String)),
                    onTap: () => Navigator.push(context,
                        MaterialPageRoute(builder: (_) => UserProfilePage(uid: p['id'] as String))),
                  ),
                ),
              if (_searched && _results.isEmpty)
                m.Text(t('এই ইউজারনেমে কাউকে পাওয়া যায়নি।',
                    'No one found with this username.')),
            ],
          ),
        ),
      ),
    );
  }
}
