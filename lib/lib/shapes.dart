import 'dart:math';
import 'package:flutter/material.dart';

typedef PathB = Path Function(Rect r);

class ShapeDef {
  final String name;
  final PathB build;
  final List<Color> colors;
  final bool orbit;
  const ShapeDef(this.name, this.build, this.colors, {this.orbit = false});
}

Path _poly(Rect r, int n, double rot) {
  final c = r.center, rad = r.width / 2, p = Path();
  for (var i = 0; i < n; i++) {
    final a = rot + 2 * pi * i / n;
    final x = c.dx + rad * cos(a), y = c.dy + rad * sin(a);
    i == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
  }
  return p..close();
}

Path _blob(Rect r, int k, double amp, double ph) {
  final c = r.center, r0 = r.width / 2 / (1 + amp), p = Path();
  for (var i = 0; i <= 120; i++) {
    final a = 2 * pi * i / 120;
    final rr = r0 * (1 + amp * cos(k * a + ph));
    final x = c.dx + rr * cos(a), y = c.dy + rr * sin(a);
    i == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
  }
  return p..close();
}

Path _super(Rect r, double n) {
  final c = r.center, rad = r.width / 2, p = Path();
  for (var i = 0; i <= 120; i++) {
    final a = 2 * pi * i / 120;
    final ca = cos(a), sa = sin(a);
    final x = c.dx + rad * ca.sign * pow(ca.abs(), 2 / n);
    final y = c.dy + rad * sa.sign * pow(sa.abs(), 2 / n);
    i == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
  }
  return p..close();
}

Path _star4(Rect r) {
  final c = r.center, rad = r.width / 2, p = Path();
  Offset tip(int i) => Offset(c.dx + rad * cos(i * pi / 2), c.dy + rad * sin(i * pi / 2));
  p.moveTo(tip(0).dx, tip(0).dy);
  for (var i = 0; i < 4; i++) {
    final mid = (i + .5) * pi / 2;
    final ctl = Offset(c.dx + rad * .2 * cos(mid), c.dy + rad * .2 * sin(mid));
    final n = tip(i + 1);
    p.quadraticBezierTo(ctl.dx, ctl.dy, n.dx, n.dy);
  }
  return p..close();
}

Path _hexagram(Rect r) =>
    Path.combine(PathOperation.union, _poly(r, 3, -pi / 2), _poly(r, 3, pi / 2));

Path _rrect(Rect r) => Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(r.width * .24)));

Path _circle(Rect r) => Path()..addOval(r);

final List<ShapeDef> shapes = [
  ShapeDef('Hexagon', (r) => _poly(r, 6, 0), const [Color(0xFF1E3CFF), Color(0xFF00C6FF), Color(0xFF1E3CFF)]),
  ShapeDef('Diamond', (r) => _poly(r, 4, -pi / 2), const [Color(0xFFFFD166), Color(0xFF8A5A00), Color(0xFFFFD166)]),
  ShapeDef('Trio', (r) => _blob(r, 3, .12, -pi / 2), const [Color(0xFF7B2FF7), Color(0xFFD4A5FF), Color(0xFF7B2FF7)]),
  ShapeDef('Hexagram', _hexagram, const [Color(0xFFE60023), Color(0xFF2B0006), Color(0xFFE60023)]),
  ShapeDef('Pixel', _rrect, const [Color(0xFF7CFF3A), Color(0xFF0B3D0B), Color(0xFF7CFF3A)]),
  ShapeDef('Circle', _circle, const [Color(0xFFFF8A00), Color(0xFF222222), Color(0xFFFF8A00)]),
  ShapeDef('Pentagon', (r) => _poly(r, 5, -pi / 2), const [Color(0xFF0F4C81), Color(0xFF3FB6E8), Color(0xFF0F4C81)]),
  ShapeDef('Wave', (r) => _blob(r, 5, .09, 0.4), const [Color(0xFF00C2FF), Color(0xFF0033A0), Color(0xFF00C2FF)]),
  ShapeDef('Sparkle', _star4, const [Color(0xFF9B30FF), Color(0xFF2A0A4A), Color(0xFF9B30FF)]),
  ShapeDef('Orbit', _circle, const [Color(0xFF7B2FF7), Color(0xFF1A1A2E), Color(0xFFB57BFF)], orbit: true),
  ShapeDef('Squircle', (r) => _super(r, 4.5), const [Color(0xFFE0A526), Color(0xFF3A2A00), Color(0xFFE0A526)]),
  ShapeDef('Octagon', (r) => _poly(r, 8, pi / 8), const [Color(0xFF00E5FF), Color(0xFF123B52), Color(0xFF00E5FF)]),
];

class _Clip extends CustomClipper<Path> {
  final ShapeDef d;
  _Clip(this.d);
  @override
  Path getClip(Size s) => d.build((Offset.zero & s).deflate(s.width * .085));
  @override
  bool shouldReclip(covariant CustomClipper<Path> o) => true;
}

class _Frame extends CustomPainter {
  final ShapeDef d;
  _Frame(this.d);
  @override
  void paint(Canvas canvas, Size s) {
    final rect = (Offset.zero & s).deflate(s.width * .05);
    final path = d.build(rect);
    final sweep = SweepGradient(colors: d.colors).createShader(rect);
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = s.width * .075
          ..strokeJoin = StrokeJoin.round
          ..shader = sweep);
    canvas.drawPath(
        d.build((Offset.zero & s).deflate(s.width * .02)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(1, s.width * .012)
          ..strokeJoin = StrokeJoin.round
          ..color = d.colors.first.withValues(alpha: .55));
    if (d.orbit) {
      for (var i = 0; i < 3; i++) {
        final a = (200 + i * 120) * pi / 180;
        final c = s.center(Offset.zero) + Offset(cos(a), sin(a)) * (s.width * .46);
        canvas.drawCircle(c, s.width * (.035 + i * .007), Paint()..color = d.colors[i % d.colors.length]);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter o) => true;
}

class ShapeAvatar extends StatelessWidget {
  final String? url;
  final String name;
  final int shape;
  final double size;
  const ShapeAvatar({super.key, this.url, required this.name, required this.shape, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final d = shapes[shape.clamp(0, shapes.length - 1).toInt()];
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    final fallback = Container(
      color: d.colors.first.withValues(alpha: .85),
      alignment: Alignment.center,
      child: Text(initial,
          style: TextStyle(color: Colors.white, fontSize: size * .38, fontWeight: FontWeight.bold)),
    );
    final img = (url == null || url!.isEmpty)
        ? fallback
        : Image.network(url!, fit: BoxFit.cover, width: size, height: size,
            errorBuilder: (_, __, ___) => fallback);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        foregroundPainter: _Frame(d),
        child: ClipPath(clipper: _Clip(d), child: img),
      ),
    );
  }
}
