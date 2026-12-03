import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;

import 'i18n.dart';
import 'chat_page.dart' show ImageViewPage;
import 'main.dart' show profiles, myId;
import 'group_profile.dart' show groupMeta, groupMetaTick;
import 'user_profile_page.dart' show UserProfilePage;
import 'shapes.dart';

// গাছের পাতার আকৃতি, ৩০ ডিগ্রি বাঁকানো
class LeafClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final side = size.shortestSide * 0.74;
    final c = size.center(Offset.zero);
    final rect = Rect.fromCenter(center: c, width: side, height: side);
    final leaf = Path()
      ..addRRect(RRect.fromRectAndCorners(
        rect,
        topRight: Radius.circular(side),
        bottomLeft: Radius.circular(side),
      ));
    final mat = Matrix4.translationValues(c.dx, c.dy, 0) *
        Matrix4.rotationZ(30 * math.pi / 180) *
        Matrix4.translationValues(-c.dx, -c.dy, 0);
    return leaf.transform(mat.storage);
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

// প্রোফাইল ছবি (পাতার আকৃতি) + অনলাইন সবুজ বিন্দু
class Avatar extends StatelessWidget {
  final String name;
  final bool online;
  final double radius;
  final bool group;
  final String? uid;
  final String? gid; // গ্রুপের id (গ্রুপের ছবি/আকৃতির জন্য)
  final String? url;
  final bool profile; // ট্যাপ করলে ওই ইউজারের প্রোফাইল খুলবে
  final bool viewable; // ট্যাপ করলে বড় করে দেখা যাবে

  const Avatar(this.name,
      {super.key,
      this.online = false,
      this.radius = 24,
      this.group = false,
      this.uid,
      this.gid,
      this.url,
      this.viewable = false,
      this.profile = true});

  Widget _placeholder(ColorScheme scheme) {
    return Container(
      color: scheme.primaryContainer,
      alignment: Alignment.center,
      child: group
          ? Icon(Icons.groups, size: radius * 0.9, color: scheme.onPrimaryContainer)
          : Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
              style: TextStyle(fontSize: radius * 0.8, color: scheme.onPrimaryContainer)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final core = gid != null
        ? ValueListenableBuilder<int>(valueListenable: groupMetaTick, builder: (c, _, __) => _core(c))
        : _core(context);
    if (!viewable && profile && uid != null && !group) {
      return GestureDetector(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => UserProfilePage(uid: uid!))),
        child: core,
      );
    }
    if (!viewable || uid == null) return core;
    final u = profiles[uid]?['avatar_url'];
    if (u is! String || u.isEmpty) return core;
    final can = uid == myId || profiles[uid]?['avatar_public'] == true;
    return GestureDetector(
      onTap: () => Navigator.push(
          context, MaterialPageRoute(builder: (_) => ImageViewPage(url: u, canSave: can))),
      child: core,
    );
  }

  Widget _core(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = radius * 2;
    String? img = url;
    if (img == null && uid != null) {
      final v = profiles[uid]?['avatar_url'];
      if (v is String) img = v;
    }
    final sv = uid == null ? null : profiles[uid]?['shape'];
    final shapeIdx = sv is int ? sv : 5;
    final gm = (group && gid != null) ? groupMeta[gid] : null;
    final gUrl = gm?['avatar_url'] as String?;
    final gShape = gm?['shape'];
    final useShape = gm != null && ((gUrl != null && gUrl.isNotEmpty) || gShape is int);
    final leaf = (group && useShape)
        ? ShapeAvatar(url: gUrl, name: name, shape: gShape is int ? gShape : 5, size: s)
        : !group
        ? ShapeAvatar(url: img, name: name, shape: shapeIdx, size: s)
        : ClipPath(
      clipper: LeafClipper(),
      child: SizedBox(
        width: s,
        height: s,
        child: (img != null && img.isNotEmpty)
            ? Image.network(img,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _placeholder(scheme))
            : _placeholder(scheme),
      ),
    );
    return SizedBox(
      width: s,
      height: s,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          leaf,
          if (online)
            Positioned(
              right: s * 0.06,
              bottom: s * 0.06,
              child: Container(
                width: s * 0.24,
                height: s * 0.24,
                decoration: BoxDecoration(
                  color: Colors.green,
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.surface, width: 2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
