import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import 'i18n.dart';
import 'main.dart';
import 'ui_tabs.dart';

/// পুরনো ৮টা সাধারণ ওয়ালপেপারের পরে নতুন থিমগুলোর ইনডেক্স শুরু
const kThemeBase = 8;

enum Deco { none, moon, leaves, waves, sunset, leavesLight, butterfly, clouds, neon, mountains, marble, aurora, sakura }

class ChatThemeDef {
  final String name, emoji;
  final List<Color> bg;
  final Color mine, theirs, mineText, theirText, accent, field;
  final bool dark;
  final Deco deco;
  final String? img;
  const ChatThemeDef(this.name, this.emoji, this.bg, this.mine, this.theirs, this.mineText, this.theirText,
      this.accent, this.field, this.dark, this.deco, {this.img});
  Color get fg => dark ? Colors.white : const Color(0xFF14201E);
}

const chatThemes = <ChatThemeDef>[
  ChatThemeDef('Midnight Sky', '🌙', [Color(0xFF0A1633), Color(0xFF16346B)], Color(0xFF1D5CC9), Color(0x33FFFFFF),
      Colors.white, Colors.white, Color(0xFF2F8BFF), Color(0x40000000), true, Deco.moon),
  ChatThemeDef('Forest Green', '🌿', [Color(0xFF14391F), Color(0xFF3E7B2B)], Color(0xFF2E9E4A), Color(0x55E8F3D8),
      Colors.white, Colors.white, Color(0xFF22B455), Color(0x40000000), true, Deco.leaves),
  ChatThemeDef('Ocean Breeze', '🌊', [Color(0xFF0E5E78), Color(0xFF39B6C9)], Color(0xFFBFE9F2), Color(0x66FFFFFF),
      Color(0xFF0B3C4A), Colors.white, Color(0xFF3AA7F0), Color(0x40000000), true, Deco.waves),
  ChatThemeDef('Sunset Glow', '🌅', [Color(0xFF7A3A66), Color(0xFFFF9A6B)], Color(0xFFFFE3D2), Color(0x55FFFFFF),
      Color(0xFF4A2230), Colors.white, Color(0xFFFF8F70), Color(0x40000000), true, Deco.sunset),
  ChatThemeDef('Minimal Light', '✨', [Color(0xFFF4F5F6), Color(0xFFE4E7E9)], Color(0xFFDDF5D8), Colors.white,
      Color(0xFF14201E), Color(0xFF14201E), Color(0xFF1F9D4C), Color(0xFFFFFFFF), false, Deco.leavesLight),
  ChatThemeDef('Dark Purple', '🦋', [Color(0xFF0D0620), Color(0xFF241046)], Color(0xFF5B2BD1), Color(0x33FFFFFF),
      Colors.white, Colors.white, Color(0xFF8A4DFF), Color(0x40000000), true, Deco.butterfly),
  ChatThemeDef('Dreamy Clouds', '☁️', [Color(0xFF8E7CF0), Color(0xFFE2C9F5)], Color(0xFFDDE8FF), Color(0x66FFFFFF),
      Color(0xFF1E2A5A), Color(0xFF2A2250), Color(0xFF6D8BFF), Color(0x55FFFFFF), false, Deco.clouds),
  ChatThemeDef('Neon Tech', '⚡', [Color(0xFF03061A), Color(0xFF0B1240)], Color(0xFF123A8F), Color(0x33FFFFFF),
      Colors.white, Colors.white, Color(0xFF1E88FF), Color(0x40000000), true, Deco.neon),
  ChatThemeDef('Mountains', '🏔', [Color(0xFFCFE3F6), Color(0xFF6C98C9)], Color(0xFFBFE3FF), Color(0x77FFFFFF),
      Color(0xFF0E2B4A), Color(0xFF0E2B4A), Color(0xFF2F86E8), Color(0x66FFFFFF), false, Deco.mountains),
  ChatThemeDef('Black Gold', '💎', [Color(0xFF050505), Color(0xFF17130A)], Color(0xFF3A2D0C), Color(0x22FFFFFF),
      Color(0xFFFFE9A8), Colors.white, Color(0xFFE5B13A), Color(0x55000000), true, Deco.marble),
  ChatThemeDef('Aurora', '⭐', [Color(0xFF04201F), Color(0xFF0F5D52)], Color(0xFF19C9A8), Color(0x33FFFFFF),
      Color(0xFF042B27), Colors.white, Color(0xFF19D3B0), Color(0x40000000), true, Deco.aurora),
  ChatThemeDef('Sakura Vibes', '🌸', [Color(0xFF2A0F2E), Color(0xFF5C2250)], Color(0xFFFFB3D1), Color(0x33FFFFFF),
      Color(0xFF4A1230), Colors.white, Color(0xFFFF7EB6), Color(0x40000000), true, Deco.sakura),
  ChatThemeDef('Purple Dusk', '🌌', [Color(0xFF5B3FC9), Color(0xFFC9A5F5)], Color(0xFF4A2BB0), Color(0xEEF0E6FF),
      Colors.white, Color(0xFF2B1B5E), Color(0xFF7B5CF0), Color(0xCCEDE3FF), true, Deco.moon),
  ChatThemeDef('Turquoise Beach', '🏖', [Color(0xFF000000), Color(0xFF000000)], Color(0xFF0E9AA7), Color(0xE6FFFFFF),
      Color(0xFFFFFFFF), Color(0xFF0B3C4A), Color(0xFF0E9AA7), Color(0xCCFFFFFF), false, Deco.none, img: 'assets/wallpapers/beach.jpg'),
  ChatThemeDef('City Sunset', '🌇', [Color(0xFF000000), Color(0xFF000000)], Color(0xFFE0486B), Color(0x73000000),
      Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0xFFFF7A59), Color(0x66000000), true, Deco.none, img: 'assets/wallpapers/sunset.jpg'),
  ChatThemeDef('Misty Forest', '🌲', [Color(0xFF000000), Color(0xFF000000)], Color(0xFF2E9E4A), Color(0x80000000),
      Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0xFF3DBE5E), Color(0x66000000), true, Deco.none, img: 'assets/wallpapers/forest.jpg'),
  ChatThemeDef('Dark Waves', '🖤', [Color(0xFF000000), Color(0xFF000000)], Color(0xFF50505A), Color(0x40FFFFFF),
      Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0xFF9A9AA6), Color(0x66000000), true, Deco.none, img: 'assets/wallpapers/dark.jpg'),
  ChatThemeDef('Red', '●', [Color(0xFFF4F4F6), Color(0xFFF4F4F6)], Color(0xFFEF5350), Color(0xFFFCE6E6),
      Colors.white, Color(0xFF1B1B2F), Color(0xFFEF5350), Color(0xFFFFFFFF), false, Deco.none),
  ChatThemeDef('Orange', '●', [Color(0xFFF4F4F6), Color(0xFFF4F4F6)], Color(0xFFFF7043), Color(0xFFFFEAE4),
      Colors.white, Color(0xFF1B1B2F), Color(0xFFFF7043), Color(0xFFFFFFFF), false, Deco.none),
  ChatThemeDef('Blue', '●', [Color(0xFFF4F4F6), Color(0xFFF4F4F6)], Color(0xFF42A5F5), Color(0xFFE4F2FD),
      Colors.white, Color(0xFF1B1B2F), Color(0xFF42A5F5), Color(0xFFFFFFFF), false, Deco.none),
  ChatThemeDef('Green', '●', [Color(0xFFF4F4F6), Color(0xFFF4F4F6)], Color(0xFF66BB6A), Color(0xFFE9F5EA),
      Colors.white, Color(0xFF1B1B2F), Color(0xFF66BB6A), Color(0xFFFFFFFF), false, Deco.none),
  ChatThemeDef('Teal', '●', [Color(0xFFF4F4F6), Color(0xFFF4F4F6)], Color(0xFF26A69A), Color(0xFFE0F2F0),
      Colors.white, Color(0xFF1B1B2F), Color(0xFF26A69A), Color(0xFFFFFFFF), false, Deco.none),
  ChatThemeDef('Amber', '●', [Color(0xFFF4F4F6), Color(0xFFF4F4F6)], Color(0xFFFFB300), Color(0xFFFFF4DB),
      Colors.white, Color(0xFF1B1B2F), Color(0xFFFFB300), Color(0xFFFFFFFF), false, Deco.none),
  ChatThemeDef('Pink', '●', [Color(0xFFF4F4F6), Color(0xFFF4F4F6)], Color(0xFFEC407A), Color(0xFFFCE4EC),
      Colors.white, Color(0xFF1B1B2F), Color(0xFFEC407A), Color(0xFFFFFFFF), false, Deco.none),
  ChatThemeDef('Indigo', '●', [Color(0xFFF4F4F6), Color(0xFFF4F4F6)], Color(0xFF3F51B5), Color(0xFFE4E6F4),
      Colors.white, Color(0xFF1B1B2F), Color(0xFF3F51B5), Color(0xFFFFFFFF), false, Deco.none),
  ChatThemeDef('Slate', '●', [Color(0xFFF4F4F6), Color(0xFFF4F4F6)], Color(0xFF78909C), Color(0xFFECEFF1),
      Colors.white, Color(0xFF1B1B2F), Color(0xFF78909C), Color(0xFFFFFFFF), false, Deco.none),
  ChatThemeDef('Brown', '●', [Color(0xFFF4F4F6), Color(0xFFF4F4F6)], Color(0xFF8D6E63), Color(0xFFEFEAE9),
      Colors.white, Color(0xFF1B1B2F), Color(0xFF8D6E63), Color(0xFFFFFFFF), false, Deco.none),
  ChatThemeDef('Cyan', '●', [Color(0xFFF4F4F6), Color(0xFFF4F4F6)], Color(0xFF26C6DA), Color(0xFFE0F7F9),
      Colors.white, Color(0xFF1B1B2F), Color(0xFF26C6DA), Color(0xFFFFFFFF), false, Deco.none),
  ChatThemeDef('Lime', '●', [Color(0xFFF4F4F6), Color(0xFFF4F4F6)], Color(0xFF9CCC65), Color(0xFFF1F7E9),
      Colors.white, Color(0xFF1B1B2F), Color(0xFF9CCC65), Color(0xFFFFFFFF), false, Deco.none),
  ChatThemeDef('Purple', '●', [Color(0xFFF4F4F6), Color(0xFFF4F4F6)], Color(0xFFAB47BC), Color(0xFFF3E5F5),
      Colors.white, Color(0xFF1B1B2F), Color(0xFFAB47BC), Color(0xFFFFFFFF), false, Deco.none),
  ChatThemeDef('Violet', '●', [Color(0xFFF4F4F6), Color(0xFFF4F4F6)], Color(0xFF7E57C2), Color(0xFFECE7F6),
      Colors.white, Color(0xFF1B1B2F), Color(0xFF7E57C2), Color(0xFFFFFFFF), false, Deco.none),
  ChatThemeDef('Graphite', '●', [Color(0xFFF4F4F6), Color(0xFFF4F4F6)], Color(0xFF616161), Color(0xFFE8E8E8),
      Colors.white, Color(0xFF1B1B2F), Color(0xFF616161), Color(0xFFFFFFFF), false, Deco.none),
];

ChatThemeDef? chatThemeOf(int? i) {
  if (i == null) return null;
  final k = i - kThemeBase;
  return (k >= 0 && k < chatThemes.length) ? chatThemes[k] : null;
}

/// থিমের ব্যাকগ্রাউন্ড (গ্রেডিয়েন্ট + ছোট সাজসজ্জা)
class ThemeBackdrop extends StatelessWidget {
  final ChatThemeDef th;
  const ThemeBackdrop(this.th, {super.key});
  @override
  Widget build(BuildContext context) {
    if (th.img != null) {
      return Stack(fit: StackFit.expand, children: [
        Image.asset(th.img!, fit: BoxFit.cover),
        if (th.dark) const ColoredBox(color: Color(0x33000000)),
      ]);
    }
    return RepaintBoundary(child: CustomPaint(painter: _P(th), size: Size.infinite));
  }
}

class _P extends CustomPainter {
  final ChatThemeDef t;
  _P(this.t);

  @override
  bool shouldRepaint(covariant _P o) => o.t != t;

  @override
  void paint(Canvas c, Size s) {
    final r = Offset.zero & s;
    c.drawRect(r, Paint()..shader = LinearGradient(colors: t.bg, begin: Alignment.topCenter, end: Alignment.bottomCenter).createShader(r));
    final rnd = math.Random(7);
    final p = Paint();
    void stars(int n, [double maxY = .6]) {
      p.color = Colors.white.withAlpha(190);
      for (var i = 0; i < n; i++) {
        c.drawCircle(Offset(rnd.nextDouble() * s.width, rnd.nextDouble() * s.height * maxY), rnd.nextDouble() * 1.4 + .4, p);
      }
    }

    void trees(Color col, double base, int n, double h) {
      p.color = col;
      final w = s.width / n;
      for (var i = 0; i < n; i++) {
        final x = i * w + w / 2, hh = h * (.6 + rnd.nextDouble() * .6);
        c.drawPath(
            Path()
              ..moveTo(x - w * .55, s.height * base)
              ..lineTo(x, s.height * base - hh)
              ..lineTo(x + w * .55, s.height * base)
              ..close(),
            p);
      }
      c.drawRect(Rect.fromLTWH(0, s.height * base - 1, s.width, s.height), p);
    }

    void blobs(Color col, double y, double rad, int n) {
      p.color = col;
      for (var i = 0; i < n; i++) {
        c.drawCircle(Offset(rnd.nextDouble() * s.width, s.height * y + rnd.nextDouble() * rad), rad * (.6 + rnd.nextDouble() * .6), p);
      }
    }

    switch (t.deco) {
      case Deco.none:
        break;
      case Deco.moon:
        stars(60);
        p.color = const Color(0xFFEFF3FF);
        c.drawCircle(Offset(s.width * .78, s.height * .12), 26, p);
        trees(const Color(0xFF050B1A), .96, 9, s.height * .14);
        break;
      case Deco.leaves:
        blobs(const Color(0x3398E26B), .05, 70, 7);
        blobs(const Color(0x3300240E), .78, 90, 6);
        break;
      case Deco.waves:
        p
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = Colors.white.withAlpha(60);
        for (var i = 0; i < 14; i++) {
          final y = s.height * (.25 + i * .05);
          final path = Path()..moveTo(0, y);
          for (var x = 0.0; x <= s.width; x += 8) {
            path.lineTo(x, y + math.sin(x / 28 + i) * 5);
          }
          c.drawPath(path, p);
        }
        break;
      case Deco.sunset:
        p.color = const Color(0x55FFE29A);
        c.drawCircle(Offset(s.width * .5, s.height * .8), 80, p);
        trees(const Color(0xFF2A1226), .97, 12, s.height * .09);
        break;
      case Deco.leavesLight:
        blobs(const Color(0x22607060), .12, 60, 5);
        blobs(const Color(0x1A506050), .7, 80, 4);
        break;
      case Deco.butterfly:
        stars(40);
        p.color = const Color(0x445B2BD1);
        c.drawCircle(Offset(s.width * .75, s.height * .14), 38, p);
        c.drawCircle(Offset(s.width * .3, s.height * .85), 60, p);
        break;
      case Deco.clouds:
        p.color = Colors.white.withAlpha(120);
        for (var i = 0; i < 6; i++) {
          c.drawCircle(Offset(s.width * (.1 + i * .17), s.height * .9 + (i.isEven ? 0 : 14)), 46, p);
        }
        p.color = Colors.white.withAlpha(200);
        c.drawCircle(Offset(s.width * .8, s.height * .1), 5, p);
        stars(18, .4);
        break;
      case Deco.neon:
        p
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = const Color(0xFF1E88FF);
        c.drawLine(Offset(0, s.height * .15), Offset(s.width * .35, 0), p);
        p.color = const Color(0xFF8A4DFF);
        c.drawLine(Offset(s.width, s.height * .55), Offset(s.width * .45, s.height * .95), p);
        c.drawLine(Offset(s.width, s.height * .68), Offset(s.width * .6, s.height), p);
        break;
      case Deco.mountains:
        for (var k = 0; k < 3; k++) {
          p.color = Color.lerp(const Color(0xFF9DB9DD), const Color(0xFF2E5A8F), k / 2)!.withAlpha(200);
          final path = Path()..moveTo(0, s.height);
          for (var x = 0.0; x <= s.width + 20; x += 20) {
            path.lineTo(x, s.height * (.78 - k * .06) - (math.sin(x / 55 + k * 2) + 1) * 26);
          }
          path.lineTo(s.width, s.height);
          c.drawPath(path, p..style = PaintingStyle.fill);
        }
        break;
      case Deco.marble:
        p
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = const Color(0xFFE5B13A).withAlpha(150);
        for (var i = 0; i < 6; i++) {
          final path = Path()..moveTo(rnd.nextDouble() * s.width, 0);
          var x = rnd.nextDouble() * s.width;
          for (var y = 0.0; y < s.height; y += s.height / 8) {
            x += (rnd.nextDouble() - .5) * 60;
            path.lineTo(x, y);
          }
          c.drawPath(path, p);
        }
        break;
      case Deco.aurora:
        stars(30, .4);
        for (var k = 0; k < 3; k++) {
          p
            ..style = PaintingStyle.fill
            ..color = [const Color(0x5500FFA8), const Color(0x4400C8FF), const Color(0x33A5FF7A)][k];
          final path = Path()..moveTo(0, s.height * (.12 + k * .06));
          for (var x = 0.0; x <= s.width; x += 10) {
            path.lineTo(x, s.height * (.12 + k * .06) + math.sin(x / 50 + k) * 22);
          }
          path.lineTo(s.width, s.height * (.3 + k * .06));
          path.lineTo(0, s.height * (.3 + k * .06));
          c.drawPath(path, p);
        }
        trees(const Color(0xFF02100F), .97, 10, s.height * .1);
        break;
      case Deco.sakura:
        p.color = const Color(0xCCFFB7D5);
        for (var i = 0; i < 26; i++) {
          c.drawOval(Rect.fromCenter(center: Offset(rnd.nextDouble() * s.width, rnd.nextDouble() * s.height), width: 9, height: 6), p);
        }
        break;
    }
  }
}

/// ৮টা সাধারণ + ১২টা নতুন থিম, ১টা চ্যাটের জন্য (দুজনেরই বদলায়)
class ChatThemePicker extends StatefulWidget {
  final String conversationId;
  final int current;
  final ValueChanged<int> onPicked;
  const ChatThemePicker({super.key, required this.conversationId, required this.current, required this.onPicked});
  @override
  State<ChatThemePicker> createState() => _ChatThemePickerState();
}

class _ChatThemePickerState extends State<ChatThemePicker> {
  late int _sel = widget.current;

  Future<void> _pick(int i) async {
    try {
      await supabase.rpc('set_chat_theme', params: {'cid': widget.conversationId, 'wp': i});
      setState(() => _sel = i);
      widget.onPicked(i);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: m.Text(t('থিম বদলানো যায়নি: $e', 'Could not change theme: $e'))));
    }
  }

  Widget _tile(int i, Widget preview, String label) {
    final on = i == _sel;
    return GestureDetector(
      onTap: () => _pick(i),
      child: Column(children: [
        Container(
          width: 92,
          height: 140,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? Theme.of(context).colorScheme.primary : Colors.black12, width: on ? 3 : 1),
          ),
          child: preview,
        ),
        const SizedBox(height: 4),
        m.Text(label, style: const TextStyle(fontSize: 12)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(title: m.Text(t('চ্যাট থিম', 'Chat Theme'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        m.Text(t('এই থিম শুধু এই চ্যাট/গ্রুপে, দুজনের কাছেই বদলে যাবে।', 'This theme applies only to this chat/group, for everyone in it.'),
            style: TextStyle(color: Theme.of(context).hintColor)),
        const SizedBox(height: 14),
        Wrap(spacing: 14, runSpacing: 14, children: [
          for (var i = 0; i < wallpapers.length; i++)
            _tile(i, ColoredBox(color: dark ? wallpapers[i].$3 : wallpapers[i].$2), wallpapers[i].$1),
          for (var k = 0; k < chatThemes.length; k++)
            _tile(
              kThemeBase + k,
              Stack(children: [
                Positioned.fill(child: ThemeBackdrop(chatThemes[k])),
                Positioned(
                    left: 8,
                    top: 14,
                    child: _mini(chatThemes[k].theirs, chatThemes[k].theirText, 36)),
                Positioned(
                    right: 8,
                    top: 40,
                    child: _mini(chatThemes[k].mine, chatThemes[k].mineText, 50)),
              ]),
              '${chatThemes[k].emoji} ${chatThemes[k].name}',
            ),
        ]),
      ]),
    );
  }

  Widget _mini(Color bg, Color fg, double w) => Container(
      width: w,
      height: 16,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)));
}
