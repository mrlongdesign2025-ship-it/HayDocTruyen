import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';

import '../models.dart';

/// Bảng màu của một cảnh; [ground] là nền trang giới thiệu truyện.
class ScenePalette {
  const ScenePalette(this.top, this.low, this.light, this.far, this.ground);
  final Color top, low, light, far, ground;

  static const all = [
    ScenePalette(Color(0xFFF8CF72), Color(0xFFE77E5C), Color(0xFFFFF0C4), Color(0xFFC4644E), Color(0xFF6E3529)),
    ScenePalette(Color(0xFFD9EBCB), Color(0xFF8DBB93), Color(0xFFFFFBE0), Color(0xFF5E9A79), Color(0xFF1E4034)),
    ScenePalette(Color(0xFF18244E), Color(0xFF5F62A6), Color(0xFFF6EFCB), Color(0xFF39407E), Color(0xFF191E3B)),
    ScenePalette(Color(0xFFB9DBEE), Color(0xFFF6DCC4), Color(0xFFFFFFFF), Color(0xFF7FA9BF), Color(0xFF2F4F66)),
    ScenePalette(Color(0xFFF3E3C6), Color(0xFFDDA97C), Color(0xFFFFF7E6), Color(0xFFB57B55), Color(0xFF61402E)),
    ScenePalette(Color(0xFFFBDDDD), Color(0xFFE79AA6), Color(0xFFFFF6EE), Color(0xFFBF6C81), Color(0xFF632B40)),
    ScenePalette(Color(0xFFF8DD6A), Color(0xFFEFA940), Color(0xFFFFF9DA), Color(0xFFA98A24), Color(0xFF454012)),
  ];
}

int seedOf(String s) => s.runes.fold(17, (h, c) => (h * 31 + c) & 0x3fffffff);
ScenePalette paletteOf(String title) => ScenePalette.all[seedOf(title) % ScenePalette.all.length];

/// Tranh phong cảnh vẽ bằng mã, mỗi truyện một cảnh cố định theo tên.
class ScenePainter extends CustomPainter {
  ScenePainter(this.seed) : p = ScenePalette.all[seed % ScenePalette.all.length];
  final int seed;
  final ScenePalette p;

  @override
  void paint(Canvas c, Size s) {
    final r = Random(seed);
    final w = s.width, h = s.height, u = min(w, h);
    final box = Offset.zero & s;
    c.clipRect(box);
    c.drawRect(
      box,
      Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [p.top, p.low]).createShader(box),
    );
    final night = p.top.computeLuminance() < 0.1;
    if (night) {
      final star = Paint()..color = p.light;
      for (var i = 0; i < 40; i++) {
        star.color = p.light.withValues(alpha: .3 + r.nextDouble() * .6);
        c.drawCircle(Offset(r.nextDouble() * w, r.nextDouble() * h * .55), u * (.002 + r.nextDouble() * .004), star);
      }
    }
    // Mặt trời hoặc mặt trăng với quầng sáng.
    final sun = Offset(w * (.22 + r.nextDouble() * .56), h * (.2 + r.nextDouble() * .14));
    final rad = u * (.1 + r.nextDouble() * .05);
    c.drawCircle(sun, rad * 2.1, Paint()..color = p.light.withValues(alpha: .16));
    c.drawCircle(sun, rad * 1.5, Paint()..color = p.light.withValues(alpha: .22));
    c.drawCircle(sun, rad, Paint()..color = p.light);
    // Mây dải.
    final cloud = Paint()..color = p.light.withValues(alpha: night ? .1 : .45);
    for (var i = 0; i < 4; i++) {
      final y = h * (.1 + r.nextDouble() * .3), x = r.nextDouble() * w, l = u * (.18 + r.nextDouble() * .3);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - l / 2, y, l, u * .022), Radius.circular(u)), cloud);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - l / 5, y - u * .02, l * .6, u * .022), Radius.circular(u)), cloud);
    }
    // Các lớp núi, càng gần càng sẫm.
    const layers = 4;
    for (var i = 0; i < layers; i++) {
      final t = i / (layers - 1);
      final color = Color.lerp(Color.lerp(p.far, p.low, .45), p.ground, t)!;
      final base = h * (.46 + .13 * i), amp = h * (.13 - .022 * i);
      final f1 = 1 + r.nextDouble() * 1.6, f2 = 2.5 + r.nextDouble() * 2.5, a = r.nextDouble() * 7, b = r.nextDouble() * 7;
      double y(double x) {
        final k = x / w * 2 * pi;
        final ridge = i < 2 ? 1 - (2 * ((k * f1 / pi + a) % 1) - 1).abs() : (sin(k * f1 * .6 + a) + 1) / 2;
        return base - amp * (.75 * ridge + .25 * sin(k * f2 + b));
      }

      final path = Path()..moveTo(0, h);
      for (var x = 0.0; x <= w + 1; x += max(1, w / 90)) {
        path.lineTo(x, y(x));
      }
      path
        ..lineTo(w, h)
        ..close();
      c.drawPath(path, Paint()..color = color);
      if (i >= 2) _trees(c, r, y, w, u, Color.lerp(color, Colors.black, .16)!, i == 2 ? 9 : 7, i == 2 ? .07 : .13);
      if (i == 2 && seed % 3 == 0) _pagoda(c, Offset(w * (.25 + r.nextDouble() * .5), 0), y, u * .17, Color.lerp(p.ground, Colors.black, .2)!, p.light);
    }
    // Đàn chim.
    final bird = Paint()
      ..color = (night ? p.light : p.ground).withValues(alpha: .7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(1, u * .006)
      ..strokeCap = StrokeCap.round;
    final o = Offset(w * (.2 + r.nextDouble() * .5), h * (.12 + r.nextDouble() * .1));
    for (var i = 0; i < 3 + r.nextInt(3); i++) {
      final q = o + Offset(u * .07 * i, u * .03 * ((i % 3) - 1)), k = u * (.018 + r.nextDouble() * .01);
      c.drawPath(
        Path()
          ..moveTo(q.dx - k, q.dy - k * .5)
          ..quadraticBezierTo(q.dx - k * .4, q.dy - k * .7, q.dx, q.dy)
          ..quadraticBezierTo(q.dx + k * .4, q.dy - k * .7, q.dx + k, q.dy - k * .5),
        bird,
      );
    }
  }

  void _trees(Canvas c, Random r, double Function(double) y, double w, double u, Color color, int n, double size) {
    final paint = Paint()..color = color;
    for (var i = 0; i < n; i++) {
      final x = r.nextDouble() * w, k = u * size * (.7 + r.nextDouble() * .6), g = y(x) + k * .15;
      for (var j = 0; j < 3; j++) {
        final top = g - k * (1 - .22 * j), half = k * (.16 + .08 * j);
        c.drawPath(
          Path()
            ..moveTo(x, top)
            ..lineTo(x + half, top + k * .42)
            ..lineTo(x - half, top + k * .42)
            ..close(),
          paint,
        );
      }
      c.drawRect(Rect.fromLTWH(x - k * .025, g - k * .16, k * .05, k * .22), paint);
    }
  }

  void _pagoda(Canvas c, Offset at, double Function(double) y, double k, Color color, Color glow) {
    final x = at.dx, g = y(x) + k * .08, paint = Paint()..color = color;
    for (var j = 0; j < 3; j++) {
      final half = k * (.3 - .07 * j), low = g - k * .32 * j;
      c.drawRect(Rect.fromLTRB(x - half * .7, low - k * .3, x + half * .7, low), paint);
      c.drawRect(Rect.fromLTRB(x - half * .14, low - k * .14, x + half * .14, low - k * .02), Paint()..color = glow.withValues(alpha: .85));
      c.drawPath(
        Path()
          ..moveTo(x - half * 1.5, low - k * .2)
          ..quadraticBezierTo(x - half * .6, low - k * .24, x - half * .45, low - k * .36)
          ..lineTo(x + half * .45, low - k * .36)
          ..quadraticBezierTo(x + half * .6, low - k * .24, x + half * 1.5, low - k * .2)
          ..close(),
        paint,
      );
    }
    c.drawRect(Rect.fromLTWH(x - k * .012, g - k * 1.16, k * .024, k * .2), paint);
  }

  @override
  bool shouldRepaint(ScenePainter old) => old.seed != seed;
}

class SceneArt extends StatelessWidget {
  const SceneArt(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(painter: ScenePainter(seedOf(title)), size: Size.infinite, isComplex: true),
  );
}

/// Ảnh bìa: dùng bìa thật nếu có, không thì vẽ cảnh kèm tên truyện.
class BookCover extends StatelessWidget {
  const BookCover(this.book, {super.key, required this.title, this.radius = 18, this.showTitle = true});
  final Book book;
  final String title;
  final double radius;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final drawn = Stack(
      fit: StackFit.expand,
      children: [
        SceneArt(book.title),
        if (showTitle)
          LayoutBuilder(
            builder: (_, b) {
              final p = paletteOf(book.title), k = b.maxWidth;
              return Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: EdgeInsets.all(k * .09),
                  child: Text(
                    title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(fontFamily: 'Literata', fontWeight: FontWeight.w700, fontSize: k * .115, height: 1.2, color: p.light),
                  ),
                ),
              );
            },
          ),
      ],
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: book.coverPath == null
          ? drawn
          : Image.file(File(book.coverPath!), fit: BoxFit.cover, errorBuilder: (_, _, _) => drawn),
    );
  }
}

/// Hình tròn của tác giả: một góc phong cảnh và chữ cái đầu tên.
class AuthorAvatar extends StatelessWidget {
  const AuthorAvatar(this.name, {super.key, this.size = 64});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final p = paletteOf(name);
    final last = name.trim().split(RegExp(r'\s+')).last;
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            SceneArt(name),
            ColoredBox(color: p.ground.withValues(alpha: .35)),
            Center(
              child: Text(
                last.isEmpty ? '?' : String.fromCharCode(last.runes.first).toUpperCase(),
                textScaler: TextScaler.noScaling,
                style: TextStyle(fontFamily: 'Literata', fontSize: size * .42, fontWeight: FontWeight.w700, color: p.light),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
