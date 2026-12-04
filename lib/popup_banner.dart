import 'main.dart' show openChatFromData;
import 'dart:async';

import 'package:flutter/material.dart';

import 'chat_page.dart';
import 'themes.dart';

/// অ্যাপের Navigator-এর চাবি, যাতে যেকোনো জায়গা থেকে পপআপ দেখানো যায়
final navKey = GlobalKey<NavigatorState>();

OverlayEntry? _entry;

class _PStyle {
  final List<Color> bg;
  final Color border, fg, sub, accent;
  final double radius;
  final bool dot, crown, open, heart, tilt, squareIcon;
  const _PStyle(this.bg, this.border, this.fg, this.sub, this.accent, this.radius,
      {this.dot = false,
      this.crown = false,
      this.open = false,
      this.heart = false,
      this.tilt = false,
      this.squareIcon = false});
}

// ছবির ৬টা স্টাইল: প্রতিজন প্রেরকের জন্য নিজস্ব একটা স্টাইল ঠিক হয়
const _styles = <_PStyle>[
  _PStyle([Color(0xFFF7F5FF), Color(0xFFDDD9FF)], Color(0xFF7C6CFF), Color(0xFF14123A),
      Color(0xFF4A4870), Color(0xFF4C5BFF), 34,
      squareIcon: true),
  _PStyle([Color(0xFF101A36), Color(0xFF1C3470)], Color(0xFF3E7BFF), Colors.white,
      Color(0xFFC3D3FF), Color(0xFF3E7BFF), 28,
      dot: true),
  _PStyle([Color(0xFFFFF4EC), Color(0xFFF1E7FF)], Color(0xFFFF8A5B), Color(0xFF2A1A2E),
      Color(0xFF6B5566), Color(0xFFFF6B3D), 22,
      tilt: true, squareIcon: true),
  _PStyle([Color(0xFF060606), Color(0xFF221904)], Color(0xFFE5B13A), Colors.white,
      Color(0xFFE9D9A8), Color(0xFFE5B13A), 26,
      crown: true),
  _PStyle([Color(0xFFF0EBFF), Color(0xFFC9C2FF)], Color(0x00000000), Color(0xFF241B4D),
      Color(0xFF51468A), Color(0xFFFF4D6D), 44,
      heart: true, squareIcon: true),
  _PStyle([Color(0xFFFFFFFF), Color(0xFFE6FBEF)], Color(0xFF22C55E), Color(0xFF0B2A18),
      Color(0xFF3C5E49), Color(0xFF22C55E), 28,
      open: true),
];

/// অ্যাপ খোলা থাকলে ওপরে ভেসে ওঠা নতুন মেসেজের পপআপ
void showMessagePopup({
  required String title,
  required String body,
  String? conversationId,
  bool isGroup = false,
  String? otherId,
  bool verified = false,
  VoidCallback? onTap,
}) {
  final overlay = navKey.currentState?.overlay;
  if (overlay == null) return;
  _entry?.remove();
  _entry = null;
  var gone = false;
  late OverlayEntry e;
  void close() {
    if (gone) return;
    gone = true;
    e.remove();
    if (_entry == e) _entry = null;
  }

  e = OverlayEntry(
    builder: (_) => _PopupCard(
      title: title,
      body: body,
      verified: verified,
      style: _styles[verified ? 0 : title.hashCode.abs() % _styles.length],
      onClosed: close,
      onOpen: onTap ??
          ((conversationId == null && otherId == null)
          ? null
          : () => openChatFromData({
                'conversation_id': conversationId,
                'is_group': isGroup,
                'sender_id': otherId,
                'title': title,
              })),
    ),
  );
  _entry = e;
  overlay.insert(e);
}

class _PopupCard extends StatefulWidget {
  final String title, body;
  final _PStyle style;
  final bool verified;
  final VoidCallback onClosed;
  final VoidCallback? onOpen;
  const _PopupCard(
      {this.verified = false,
      required this.title,
      required this.body,
      required this.style,
      required this.onClosed,
      this.onOpen});

  @override
  State<_PopupCard> createState() => _PopupCardState();
}

class _PopupCardState extends State<_PopupCard> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  Timer? _timer;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _c.forward();
    _timer = Timer(const Duration(seconds: 5), _dismiss);
  }

  Future<void> _dismiss() async {
    if (_closing) return;
    _closing = true;
    _timer?.cancel();
    await _c.reverse();
    widget.onClosed();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  Widget _icon(_PStyle s) {
    final a = curColor;
    final icon = Container(
      width: 58,
      height: 58,
      decoration: BoxDecoration(
        gradient: a.grad,
        borderRadius: BorderRadius.circular(s.squareIcon ? 18 : 29),
        border: s.crown ? Border.all(color: s.accent, width: 3) : null,
        boxShadow: [BoxShadow(color: a.c1.withAlpha(90), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: const Icon(Icons.chat_bubble_rounded, color: Colors.white, size: 30),
    );
    return Stack(clipBehavior: Clip.none, children: [
      icon,
      if (s.dot)
        Positioned(
          right: -1,
          bottom: -1,
          child: Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
                color: const Color(0xFF22C55E),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2)),
          ),
        )
      else
        Positioned(
          right: -6,
          top: -6,
          child: Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
            child: const Text('1',
                style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.style;
    final top = MediaQuery.of(context).padding.top + 8;
    Widget card = Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: s.bg, begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(s.radius),
        border: Border.all(color: s.border, width: 1.6),
        boxShadow: [
          BoxShadow(
              color: (s.crown ? s.accent : Colors.black).withAlpha(s.crown ? 70 : 60),
              blurRadius: 22,
              offset: const Offset(0, 10)),
        ],
      ),
      child: Row(children: [
        _icon(s),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Flexible(
                child: Text(widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: s.fg, fontSize: 18, fontWeight: FontWeight.w800, decoration: TextDecoration.none)),
              ),
              if (widget.verified)
                Padding(
                  padding: const EdgeInsets.only(left: 5),
                  child: Icon(Icons.verified, color: s.accent, size: 19),
                ),
              if (s.heart) const Text(' 💕', style: TextStyle(fontSize: 16, decoration: TextDecoration.none)),
            ]),
            const SizedBox(height: 2),
            Text(widget.body,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: s.sub, fontSize: 15, fontWeight: FontWeight.w500, decoration: TextDecoration.none)),
            if (s.open)
              Align(
                alignment: Alignment.centerRight,
                child: Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                  decoration: BoxDecoration(
                      color: s.accent.withAlpha(60), borderRadius: BorderRadius.circular(20)),
                  child: Text('Open ›',
                      style: TextStyle(
                          color: s.fg,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          decoration: TextDecoration.none)),
                ),
              ),
          ]),
        ),
        Column(children: [
          Text('now',
              style: TextStyle(color: s.sub, fontSize: 13, decoration: TextDecoration.none)),
          InkWell(
            onTap: _dismiss,
            customBorder: const CircleBorder(),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(Icons.close, color: s.fg, size: 22),
            ),
          ),
        ]),
      ]),
    );

    if (s.crown) {
      card = Stack(clipBehavior: Clip.none, children: [
        card,
        Positioned(
            left: 18,
            top: -16,
            child: Icon(Icons.workspace_premium, color: s.accent, size: 30)),
      ]);
    }
    if (s.tilt) card = Transform.rotate(angle: -0.035, child: card);

    return Positioned(
      top: top,
      left: 12,
      right: 12,
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, -1.6), end: Offset.zero)
            .animate(CurvedAnimation(parent: _c, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn)),
        child: FadeTransition(
          opacity: _c,
          child: GestureDetector(
            onTap: () {
              widget.onOpen?.call();
              _dismiss();
            },
            onVerticalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0) < -150) _dismiss();
            },
            child: Material(type: MaterialType.transparency, child: card),
          ),
        ),
      ),
    );
  }
}
