import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import 'backup.dart';
import 'i18n.dart';
import 'main.dart';
import 'themes.dart';

/// সাইন আপ / লগইনের পর একবার: Google যুক্ত করা → ব্যাকআপ থাকলে "Restore", না থাকলে নতুন ব্যাকআপ।
/// এরপর সব ব্যাকআপ নিঃশব্দে অটো হয়, বারবার Continue চাপতে হয় না।
class BackupSetupPage extends StatefulWidget {
  const BackupSetupPage({super.key});
  @override
  State<BackupSetupPage> createState() => _BackupSetupPageState();
}

class _BackupSetupPageState extends State<BackupSetupPage> {
  int _step = 0; // 0 শুরু, 1 কাজ চলছে, 2 ব্যাকআপ পাওয়া গেছে
  String _busy = '';
  String? _email, _error;
  Map<String, dynamic>? _info;

  void _work(String s) => setState(() {
        _step = 1;
        _busy = s;
        _error = null;
      });

  void _done(String msg) {
    final sm = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    sm.showSnackBar(SnackBar(content: m.Text(msg)));
  }

  Future<void> _connect() async {
    _work(t('Google অ্যাকাউন্ট যুক্ত হচ্ছে...', 'Connecting Google account...'));
    try {
      _email = await Backup.connect();
      if (!mounted) return;
      _work(t('ব্যাকআপ খোঁজা হচ্ছে...', 'Looking for a backup...'));
      final info = await Backup.peek();
      if (!mounted) return;
      if (info == null) {
        await _fresh();
      } else {
        setState(() {
          _info = info;
          _step = 2;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _step = 0;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _restore() async {
    _work(t('ব্যাকআপ ফেরত আনা হচ্ছে... একটু সময় লাগতে পারে', 'Restoring your backup... this may take a moment'));
    try {
      final msg = await Backup.restore();
      await Backup.markEnabled();
      await loadProfiles();
      if (mounted) _done(msg);
    } catch (e) {
      if (mounted) {
        setState(() {
          _step = 2;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _fresh() async {
    _work(t('ব্যাকআপ চালু হচ্ছে...', 'Setting up backup...'));
    try {
      await Backup.backupNow();
      if (mounted) _done(t('ব্যাকআপ চালু হয়েছে। এখন থেকে নিজে নিজেই ব্যাকআপ হবে।', 'Backup is on. It will now run automatically.'));
    } catch (e) {
      if (mounted) {
        setState(() {
          _step = 0;
          _error = '$e';
        });
      }
    }
  }

  String _date() {
    final d = DateTime.tryParse('${_info?['saved_at']}');
    return d == null ? '-' : d.toLocal().toString().substring(0, 16);
  }

  Widget _stat(IconData i, String v, String l) => Expanded(
        child: Column(children: [
          Icon(i, size: 22),
          const SizedBox(height: 4),
          m.Text(v, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          m.Text(l, style: const TextStyle(fontSize: 12)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final a = curColor;
    return PopScope(
      canPop: _step != 1,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 90,
                    height: 90,
                    decoration: BoxDecoration(gradient: a.grad, shape: BoxShape.circle),
                    child: const Icon(Icons.cloud_sync_rounded, size: 46, color: Colors.white),
                  ),
                  const SizedBox(height: 18),
                  m.Text(t('চ্যাট ব্যাকআপ', 'Chat backup'),
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 10),
                  if (_step == 0) ...[
                    m.Text(
                        t('তোমার Google Drive-এ চ্যাট, প্রোফাইল আর পোস্ট নিরাপদে জমা থাকবে। একবার Google অ্যাকাউন্ট বাছলেই হবে, এরপর সব ব্যাকআপ নিজে নিজেই হবে। আগের ব্যাকআপ থাকলে ফেরত আনার অপশন পাবে।',
                            'Your chats, profile and posts are saved safely in your Google Drive. Pick your Google account once, then backups run automatically. If you have an older backup you can restore it.'),
                        textAlign: TextAlign.center),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      m.Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                    ],
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _connect,
                        icon: const Icon(Icons.login),
                        label: m.Text(t('Google দিয়ে চালিয়ে যাও', 'Continue with Google')),
                      ),
                    ),
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: m.Text(t('এখন না', 'Not now'))),
                  ] else if (_step == 1) ...[
                    const SizedBox(height: 10),
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    m.Text(_busy, textAlign: TextAlign.center),
                  ] else ...[
                    m.Text(t('ব্যাকআপ পাওয়া গেছে', 'Backup found'),
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (_email != null) m.Text(_email!, style: const TextStyle(fontSize: 12)),
                    const SizedBox(height: 14),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(children: [
                          m.Text('${t('শেষ ব্যাকআপ', 'Last backup')}: ${_date()}'),
                          const SizedBox(height: 12),
                          Row(children: [
                            _stat(Icons.chat_bubble_outline, '${_info?['messages']}', t('মেসেজ', 'Messages')),
                            _stat(Icons.dynamic_feed_outlined, '${_info?['posts']}', t('পোস্ট', 'Posts')),
                            _stat(Icons.forum_outlined, '${_info?['chats']}', t('চ্যাট', 'Chats')),
                          ]),
                        ]),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      m.Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                    ],
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _restore,
                        icon: const Icon(Icons.cloud_download),
                        label: m.Text(t('ফেরত আনো (Restore)', 'Restore')),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: _fresh,
                        child: m.Text(t('ফেরত না এনে নতুন ব্যাকআপ শুরু', 'Skip restore, start a new backup')),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
