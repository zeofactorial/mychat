import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'i18n.dart';
import 'main.dart' show supabase, myId;
import 'themes.dart';

/// চ্যাট লিস্টের ওপরে বসানো "MyChat AI" এন্ট্রি
class AiChatTile extends StatelessWidget {
  const AiChatTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(gradient: curColor.grad, shape: BoxShape.circle),
        child: const Icon(Icons.auto_awesome, color: Colors.white),
      ),
      title: const m.Text('MyChat AI', style: TextStyle(fontWeight: FontWeight.w700)),
      subtitle: m.Text(t('যেকোনো প্রশ্ন করো', 'Ask me anything')),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AiChatPage())),
    );
  }
}

class AiChatPage extends StatefulWidget {
  const AiChatPage({super.key});

  @override
  State<AiChatPage> createState() => _AiChatPageState();
}

class _AiChatPageState extends State<AiChatPage> {
  final _c = TextEditingController();
  final _scroll = ScrollController();
  List<Map<String, String>> _msgs = [];
  bool _busy = false;

  String get _key => 'ai_chat_$myId';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString(_key);
    if (s != null) {
      try {
        _msgs = (jsonDecode(s) as List).map((e) => Map<String, String>.from(e as Map)).toList();
      } catch (_) {}
    }
    if (mounted) setState(() {});
    _down();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(_msgs.length > 60 ? _msgs.sublist(_msgs.length - 60) : _msgs));
  }

  void _down() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  Future<void> _send() async {
    final text = _c.text.trim();
    if (text.isEmpty || _busy) return;
    _c.clear();
    setState(() {
      _msgs.add({'role': 'user', 'text': text});
      _busy = true;
    });
    _down();
    String reply;
    try {
      final r = await supabase.functions.invoke('ask-ai', body: {'messages': _msgs});
      final d = r.data;
      reply = (d is Map ? d['text'] : null)?.toString() ?? '...';
    } on FunctionException catch (e) {
      final d = e.details;
      final code = d is Map ? d['error']?.toString() : null;
      if (code == 'limit') {
        reply = t('আজকের প্রশ্নের সীমা শেষ। কাল আবার চেষ্টা করো।', "You've reached today's question limit. Try again tomorrow.");
      } else if (code == 'busy' || e.status == 429) {
        reply = t('এখন অনেকে ব্যবহার করছে, একটু পরে আবার চেষ্টা করো।', 'Too many requests right now. Please try again shortly.');
      } else {
        reply = t('উত্তর আনা যায়নি। আবার চেষ্টা করো।', 'Could not get a reply. Please try again.');
      }
    } catch (_) {
      reply = t('ইন্টারনেট সংযোগ দেখো, তারপর আবার চেষ্টা করো।', 'Check your connection and try again.');
    }
    if (!mounted) return;
    setState(() {
      _msgs.add({'role': 'model', 'text': reply});
      _busy = false;
    });
    _save();
    _down();
  }

  Future<void> _clear() async {
    setState(() => _msgs = []);
    _save();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const m.Text('MyChat AI'),
        actions: [
          IconButton(
            tooltip: t('মুছে ফেলো', 'Clear'),
            icon: const Icon(Icons.delete_outline),
            onPressed: _msgs.isEmpty ? null : _clear,
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: _msgs.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: m.Text(
                      t('কিছু জিজ্ঞেস করো, আমি উত্তর দেব।\nপ্রতিদিন সীমিত সংখ্যক প্রশ্ন করা যায়।', 'Ask me something and I will answer.\nThere is a daily question limit.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Theme.of(context).hintColor),
                    ),
                  ),
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(12),
                  itemCount: _msgs.length + (_busy ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (i == _msgs.length) {
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(16)),
                          child: const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                        ),
                      );
                    }
                    final me = _msgs[i]['role'] == 'user';
                    return Align(
                      alignment: me ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .8),
                        decoration: BoxDecoration(
                          color: me ? cs.primaryContainer : cs.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: SelectableText(_msgs[i]['text'] ?? ''),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _c,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: t('প্রশ্ন লেখো...', 'Type a question...'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filled(onPressed: _busy ? null : _send, icon: const Icon(Icons.send)),
            ]),
          ),
        ),
      ]),
    );
  }
}
