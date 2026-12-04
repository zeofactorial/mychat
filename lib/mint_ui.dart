import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import 'i18n.dart';
import 'themes.dart';

/// হালকা মিন্ট ব্যাকগ্রাউন্ড: নরম বৃত্ত + নিচে ঢেউ (শুধু লাইট মোডে)
class MintBg extends StatelessWidget {
  const MintBg({super.key});
  @override
  Widget build(BuildContext context) {
    if (Theme.of(context).brightness == Brightness.dark) return const SizedBox.shrink();
    return IgnorePointer(child: CustomPaint(painter: _MintPainter(curColor.c1), size: Size.infinite));
  }
}

class _MintPainter extends CustomPainter {
  final Color c;
  _MintPainter(this.c);
  @override
  bool shouldRepaint(covariant _MintPainter o) => o.c != c;

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..color = c.withAlpha(22);
    canvas.drawCircle(Offset(-30, s.height * .06), 120, p);
    canvas.drawCircle(Offset(s.width + 20, s.height * .22), 90, Paint()..color = c.withAlpha(16));
    for (var k = 0; k < 2; k++) {
      final y = s.height * (.82 + k * .06);
      final path = Path()..moveTo(0, s.height);
      path.lineTo(0, y);
      for (var x = 0.0; x <= s.width; x += 8) {
        path.lineTo(x, y + _sin(x / (s.width / (2.2 + k))) * 16);
      }
      path.lineTo(s.width, s.height);
      path.close();
      canvas.drawPath(path, Paint()..color = c.withAlpha(k == 0 ? 20 : 12));
    }
  }

  double _sin(double v) {
    // সাইন ছাড়া ছোট অনুমান (dart:math ছাড়াই)
    final x = (v % 6.2831853) - 3.1415926;
    final y = -x + (x * x * x) / 6 - (x * x * x * x * x) / 120;
    return y.clamp(-1.0, 1.0);
  }
}

/// "Welcome back!" কার্ড
class WelcomeCard extends StatelessWidget {
  const WelcomeCard({super.key});
  @override
  Widget build(BuildContext context) {
    final a = curColor;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
            colors: [a.c2.withAlpha(dark ? 70 : 90), a.c1.withAlpha(dark ? 40 : 38)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(children: [
        Stack(clipBehavior: Clip.none, children: [
          Container(
            width: 66,
            height: 62,
            decoration: BoxDecoration(gradient: a.grad, borderRadius: BorderRadius.circular(22)),
            child: const Icon(Icons.chat_bubble_rounded, color: Colors.white, size: 34),
          ),
          const Positioned(right: -6, bottom: -6, child: Icon(Icons.more_horiz, color: Colors.white70, size: 0)),
        ]),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            m.Text(t('স্বাগতম!', 'Welcome back!'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            m.Text(t('সবসময় যুক্ত থাকো ✨', 'Stay connected always ✨'), style: const TextStyle(fontSize: 15)),
          ]),
        ),
      ]),
    );
  }
}

/// খালি অবস্থার ছবি + লেখা
class EmptyArt extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  const EmptyArt({super.key, required this.icon, required this.title, required this.subtitle});
  @override
  Widget build(BuildContext context) {
    final a = curColor;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 28, 28, 20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 170,
          height: 130,
          child: Stack(alignment: Alignment.center, children: [
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(shape: BoxShape.circle, color: a.c1.withAlpha(26)),
            ),
            Icon(icon, size: 78, color: a.c1),
            Positioned(top: 8, right: 18, child: Icon(Icons.auto_awesome, size: 20, color: a.c2)),
            Positioned(bottom: 14, left: 14, child: Icon(Icons.circle, size: 12, color: a.c2.withAlpha(120))),
            Positioned(top: 30, left: 10, child: Icon(Icons.circle, size: 8, color: a.c1.withAlpha(110))),
          ]),
        ),
        const SizedBox(height: 10),
        m.Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        m.Text(subtitle, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).hintColor)),
      ]),
    );
  }
}
