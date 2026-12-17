import 'dart:math';
import 'package:flutter/material.dart';

class WeatherBackground extends StatefulWidget {
  final String? condition;
  final bool isNight;

  const WeatherBackground({
    super.key,
    required this.condition,
    required this.isNight,
  });

  @override
  State<WeatherBackground> createState() => _WeatherBackgroundState();
}

class _WeatherBackgroundState extends State<WeatherBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_Particle> _particles;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();

    final rng = Random(42);
    _particles = List.generate(55, (i) {
      return _Particle(
        x: rng.nextDouble(),
        y: rng.nextDouble(),
        size: 1.5 + rng.nextDouble() * 3.5,
        speed: 1 + rng.nextInt(4), // Tam sayı: döngüde sıçrama yapmaz
        phase: rng.nextDouble() * 2 * pi,
        opacity: 0.25 + rng.nextDouble() * 0.55,
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _WeatherEffectPainter(
              progress: _controller.value,
              condition: widget.condition?.toLowerCase() ?? 'clear',
              isNight: widget.isNight,
              particles: _particles,
            ),
            size: Size.infinite,
          );
        },
      ),
    );
  }
}

class _Particle {
  final double x;
  final double y;
  final double size;
  final int speed;
  final double phase;
  final double opacity;

  const _Particle({
    required this.x,
    required this.y,
    required this.size,
    required this.speed,
    required this.phase,
    required this.opacity,
  });
}

class _WeatherEffectPainter extends CustomPainter {
  final double progress;
  final String condition;
  final bool isNight;
  final List<_Particle> particles;

  _WeatherEffectPainter({
    required this.progress,
    required this.condition,
    required this.isNight,
    required this.particles,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (condition == 'rain' ||
        condition == 'drizzle' ||
        condition == 'thunderstorm') {
      _drawRain(canvas, size);
    } else if (condition == 'snow') {
      _drawSnow(canvas, size);
    } else if (isNight && condition == 'clear') {
      _drawStars(canvas, size);
    } else if (condition == 'clouds' ||
        condition == 'mist' ||
        condition == 'fog' ||
        condition == 'haze') {
      _drawClouds(canvas, size);
      if (isNight) _drawStars(canvas, size, dimFactor: 0.35);
    } else {
      _drawSunGlow(canvas, size);
    }
  }

  void _drawRain(Canvas canvas, Size size) {
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.4;

    for (final p in particles) {
      final dy = ((p.y + progress * (p.speed * 3)) % 1.0) * size.height;
      final dx = ((p.x - progress * p.speed * 0.25) % 1.0) * size.width;
      final dropLength = 14.0 + p.size * 3.5;

      paint.color = Colors.white.withValues(alpha: p.opacity * 0.45);
      canvas.drawLine(
        Offset(dx, dy),
        Offset(dx - 3, dy + dropLength),
        paint,
      );
    }
  }

  void _drawSnow(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;

    for (final p in particles) {
      final dy = ((p.y + progress * p.speed) % 1.0) * size.height;
      final sway = sin(progress * 2 * pi * p.speed + p.phase) * 18;
      final dx = (p.x * size.width + sway) % size.width;

      paint.color = Colors.white.withValues(alpha: p.opacity * 0.75);
      canvas.drawCircle(Offset(dx, dy), p.size * 0.9, paint);
    }
  }

  void _drawStars(Canvas canvas, Size size, {double dimFactor = 1.0}) {
    final paint = Paint()..style = PaintingStyle.fill;

    for (final p in particles) {
      final dx = p.x * size.width;
      final dy = p.y * size.height * 0.65;
      final twinkle = 0.4 + 0.6 * sin(progress * 2 * pi * p.speed + p.phase).abs();

      paint.color = Colors.white.withValues(alpha: p.opacity * twinkle * dimFactor);
      canvas.drawCircle(Offset(dx, dy), p.size * 0.45, paint);
    }
  }

  void _drawClouds(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.fill
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 45);

    for (int i = 0; i < 6; i++) {
      final p = particles[i];
      final dx = ((p.x + progress) % 1.4 - 0.2) * size.width;
      final dy = (0.08 + (i * 0.11)) * size.height;
      final radius = 90.0 + (i % 3) * 35.0;

      paint.color = Colors.white.withValues(alpha: isNight ? 0.05 : 0.11);
      canvas.drawCircle(Offset(dx, dy), radius, paint);
    }
  }

  void _drawSunGlow(Canvas canvas, Size size) {
    final pulse = 1.0 + 0.06 * sin(progress * 2 * pi);
    final center = Offset(size.width * 0.85, size.height * 0.12);

    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFFFF59D).withValues(alpha: 0.35),
          const Color(0xFFFFCA28).withValues(alpha: 0.12),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: center, radius: 190 * pulse));

    canvas.drawCircle(center, 190 * pulse, glowPaint);
  }

  @override
  bool shouldRepaint(covariant _WeatherEffectPainter oldDelegate) => true;
}
