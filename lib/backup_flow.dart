import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import 'backup.dart';
import 'i18n.dart';
import 'main.dart';

/// চ্যাট ট্যাবের ওপরের Backup / Restore বার
class BackupBar extends StatelessWidget {
  const BackupBar({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(children: [
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: () => showBackupSheet(context, restore: false),
            icon: const Icon(Icons.cloud_upload_outlined),
            label: m.Text(t('ব্যাকআপ', 'Backup')),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => showBackupSheet(context, restore: true),
            icon: const Icon(Icons.cloud_download_outlined),
            label: m.Text(t('রেস্টোর', 'Restore')),
          ),
        ),
      ]),
    );
  }
}

Future<void> showBackupSheet(BuildContext context, {required bool restore}) async {
  final email = await Backup.savedEmail();
  if (!context.mounted) return;
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _BackupSheet(restore: restore, email: email),
  );
}

class _BackupSheet extends StatefulWidget {
  final bool restore;
  final String? email;
  const _BackupSheet({required this.restore, this.email});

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
    final sm = ScaffoldMessenger.of(context);
    Navigator.pop(context);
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
        ]),
      ),
    );
  }
}
