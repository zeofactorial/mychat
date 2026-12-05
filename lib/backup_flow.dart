import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:shared_preferences/shared_preferences.dart';

import 'backup.dart';
import 'i18n.dart';
import 'main.dart';

/// চ্যাট ট্যাবের ওপরের বার: অবস্থা বুঝে একটাই বাটন
///  • আগের ব্যাকআপ পাওয়া গেলে শুধু "Restore found (X MB)"
///  • নতুন আইডি হলে শুধু "Backup" (জরুরি বলে লেখা সহ)
///  • একবার ব্যাকআপ/রেস্টোর হয়ে গেলে ছোট "Backup" বাটন
class BackupBar extends StatefulWidget {
  const BackupBar({super.key});

  @override
  State<BackupBar> createState() => _BackupBarState();
}

bool _askedThisRun = false;

String _mb(int b) => b >= 10 * 1048576 ? '${(b / 1048576).toStringAsFixed(1)} MB' : '${(b / 1048576).toStringAsFixed(2)} MB';

Future<void> markBackupDone() async {
  final p = await SharedPreferences.getInstance();
  await p.setBool('backup_done_$myId', true);
}

class _BackupBarState extends State<BackupBar> {
  String _s = 'loading'; // loading | found | signin | none | done
  int _bytes = 0;
  String? _email;
  int? _last;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final p = await SharedPreferences.getInstance();
    if (p.getBool('backup_done_$myId') == true) {
      if (mounted) setState(() {
        _s = 'done';
        _last = p.getInt('last_backup');
      });
      return;
    }
    final r = await Backup.probe();
    if (!mounted) return;
    setState(() {
      _s = r['state'] as String;
      _bytes = (r['bytes'] as int?) ?? 0;
      _email = r['email'] as String?;
    });
    // নতুন অ্যাকাউন্ট (বা ব্যাকআপ নেই): স্ক্রিনের মাঝখানে পপআপ, এক ক্লিকে ব্যাকআপ চালু
    if (_s == 'none' && !_askedThisRun) {
      _askedThisRun = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final ok = await showBackupDialog(context);
        if (ok == true) _check();
      });
    }
  }

  Future<void> _open(bool restore) async {
    final ok = await showBackupSheet(context, restore: restore);
    if (ok == true) _check();
  }

  Widget _card(BuildContext context, {required IconData icon, required String title, String? sub, required String button, required VoidCallback onTap, bool warn = false}) {
    final cs = Theme.of(context).colorScheme;
    final bg = warn ? cs.tertiaryContainer : cs.primaryContainer;
    final fg = warn ? cs.onTertiaryContainer : cs.onPrimaryContainer;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Icon(icon, color: fg),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              m.Text(title, style: TextStyle(fontWeight: FontWeight.w700, color: fg)),
              if (sub != null) m.Text(sub, style: TextStyle(fontSize: 12, color: fg.withAlpha(190))),
            ]),
          ),
          const SizedBox(width: 8),
          FilledButton(onPressed: onTap, child: m.Text(button)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    switch (_s) {
      case 'found':
        return _card(context,
            icon: Icons.cloud_download_outlined,
            title: t('রেস্টোর পাওয়া গেছে (${_mb(_bytes)})', 'Restore found (${_mb(_bytes)})'),
            sub: _email,
            button: t('রেস্টোর', 'Restore'),
            onTap: () => _open(true));
      case 'signin':
        return _card(context,
            icon: Icons.cloud_download_outlined,
            title: t('আগের ব্যাকআপ ফেরত আনো', 'Restore your previous backup'),
            sub: _email,
            button: t('রেস্টোর', 'Restore'),
            onTap: () => _open(true));
      case 'none':
      case 'done':
      default:
        return const SizedBox.shrink();
    }
  }
}

Future<bool?> showBackupDialog(BuildContext context) async {
  final email = await Backup.savedEmail();
  if (!context.mounted) return null;
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.only(top: 20),
        child: _BackupSheet(restore: false, email: email, dialog: true),
      ),
    ),
  );
}

Future<bool?> showBackupSheet(BuildContext context, {required bool restore}) async {
  final email = await Backup.savedEmail();
  if (!context.mounted) return null;
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _BackupSheet(restore: restore, email: email),
  );
}

class _BackupSheet extends StatefulWidget {
  final bool restore;
  final String? email;
  final bool dialog;
  const _BackupSheet({required this.restore, this.email, this.dialog = false});

  @override
  State<_BackupSheet> createState() => _BackupSheetState();
}

class _BackupSheetState extends State<_BackupSheet> {
  String? _email;
  bool _busy = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    _email = widget.email;
  }

  Future<bool> _pick() async {
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      final e = await Backup.chooseAccount();
      if (mounted) setState(() => _email = e);
      if (mounted) setState(() => _busy = false);
      return true;
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _err = '$e';
        });
      }
      return false;
    }
  }

  void _finish(String msg) {
    markBackupDone();
    final sm = ScaffoldMessenger.of(context);
    Navigator.pop(context, true);
    sm.showSnackBar(SnackBar(content: m.Text(msg)));
  }

  Future<void> _run() async {
    if (_email == null && !await _pick()) return;
    final email = _email!;
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      await Backup.useSaved(email);
      if (widget.restore) {
        final info = await Backup.peek();
        if (info == null) {
          throw t('এই Gmail-এ কোনো ব্যাকআপ পাওয়া যায়নি ($email)', 'No backup found in $email');
        }
        final msg = await Backup.restore();
        await Backup.markEnabled();
        await loadProfiles();
        if (mounted) _finish(msg);
      } else {
        final n = await Backup.backupNow();
        if (mounted) _finish(t('ব্যাকআপ হয়েছে ($n টা মেসেজ) • $email', 'Backup saved ($n messages) • $email'));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _err = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final r = widget.restore;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          m.Text(r ? t('রেস্টোর', 'Restore') : t('ব্যাকআপ', 'Backup'),
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          m.Text(
            r
                ? t('নিচের Gmail-এর Google Drive থেকে তোমার চ্যাট, প্রোফাইল ও সেটিংস ফেরত আনা হবে।',
                    'Your chats, profile and settings will be restored from the Google Drive of the Gmail below.')
                : t('তোমার চ্যাট, প্রোফাইল ও সেটিংস নিচের Gmail-এর Google Drive-এ (লুকানো ফোল্ডারে) জমা হবে।',
                    'Your chats, profile and settings will be saved to the Google Drive (hidden folder) of the Gmail below.'),
            style: TextStyle(color: Theme.of(context).hintColor),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              Icon(Icons.mail_outline, color: cs.onPrimaryContainer),
              const SizedBox(width: 10),
              Expanded(
                child: m.Text(_email ?? t('কোনো Gmail বাছা হয়নি', 'No Gmail selected'),
                    style: TextStyle(fontWeight: FontWeight.w600, color: cs.onPrimaryContainer)),
              ),
              TextButton(
                onPressed: _busy ? null : _pick,
                child: m.Text(_email == null ? t('বাছো', 'Select') : t('বদলাও', 'Change')),
              ),
            ]),
          ),
          if (_err != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: m.Text(_err!, style: const TextStyle(color: Colors.red)),
            ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy ? null : _run,
              icon: _busy
                  ? const SizedBox(
                      width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Icon(r ? Icons.cloud_download : Icons.cloud_upload),
              label: m.Text(_busy
                  ? t('অপেক্ষা করো...', 'Please wait...')
                  : r
                      ? t('এই Gmail থেকে রেস্টোর', 'Restore from this Gmail')
                      : t('এখনই ব্যাকআপ নাও', 'Back up now')),
            ),
          ),
          if (widget.dialog)
            Center(
              child: TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context, false),
                child: m.Text(t('এখন না', 'Not now')),
              ),
            ),
        ]),
      ),
    );
  }
}
