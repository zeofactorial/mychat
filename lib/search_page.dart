import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import 'i18n.dart';
import 'main.dart';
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
    if (q.isEmpty) return;
    setState(() {
      _results = profiles.values
          .where((p) =>
              p['id'] != myId && (p['username'] as String).toLowerCase() == q)
          .toList();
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
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: t('হুবহু ইউজারনেম লেখো', 'Type the exact username'),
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
                    subtitle: m.Text(t('চ্যাট শুরু করতে চাপো', 'Tap to start chatting')),
                    trailing: const Icon(Icons.chat),
                    onTap: () => Navigator.pop(context, p['id'] as String),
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
