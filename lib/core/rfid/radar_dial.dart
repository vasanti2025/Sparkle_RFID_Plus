import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'rfid_service.dart';

/// The handheld radar from the UHF demo: rings, a sweep, and a dot per tag.
/// A higher reader value sits closer to the centre. [heading] turns the dial
/// with the device, the same way the demo rotates the radar view.
class RadarDial extends StatefulWidget {
  const RadarDial({
    super.key,
    required this.hits,
    required this.heading,
    required this.scanning,
    this.target = '',
    this.highlights = const {},
    this.size = 220,
  });

  final List<RadarHit> hits;
  final int heading;
  final bool scanning;
  final String target;
  final Set<String> highlights;
  final double size;

  @override
  State<RadarDial> createState() => _RadarDialState();
}

class _RadarDialState extends State<RadarDial> with SingleTickerProviderStateMixin {
  late final AnimationController _sweep;

  @override
  void initState() {
    super.initState();
    _sweep = AnimationController(vsync: this, duration: const Duration(seconds: 4));
    if (widget.scanning) _sweep.repeat();
  }

  @override
  void didUpdateWidget(RadarDial oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scanning && !_sweep.isAnimating) _sweep.repeat();
    if (!widget.scanning && _sweep.isAnimating) _sweep.stop();
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _sweep,
          builder: (context, _) {
            return Transform.rotate(
              angle: -widget.heading * math.pi / 180,
              child: CustomPaint(
                painter: _RadarPainter(
                  hits: widget.hits,
                  sweep: _sweep.value * math.pi * 2,
                  scanning: widget.scanning,
                  target: widget.target.trim().toLowerCase(),
                  highlights: widget.highlights,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter({
    required this.hits,
    required this.sweep,
    required this.scanning,
    required this.target,
    required this.highlights,
  });

  final List<RadarHit> hits;
  final double sweep;
  final bool scanning;
  final String target;
  final Set<String> highlights;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    canvas.drawCircle(center, radius, Paint()..color = const Color(0xFF20201E));
    final ring = Paint()
      ..color = const Color(0x66F8F2E6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawCircle(center, radius - 1, ring);
    canvas.drawCircle(center, radius * 0.66, ring);
    canvas.drawCircle(center, radius * 0.33, ring);
    canvas.drawCircle(center, radius * 0.16, Paint()..color = const Color(0xFF3A3428));
    final cross = Paint()
      ..color = const Color(0x55F8F2E6)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(center.dx, 14), Offset(center.dx, size.height - 14), cross);
    canvas.drawLine(Offset(14, center.dy), Offset(size.width - 14, center.dy), cross);
    if (scanning) {
      final shader = SweepGradient(
        startAngle: sweep,
        endAngle: sweep + 1.15,
        colors: const [Color(0x00E6C477), Color(0xCCE6C477)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, Paint()..shader = shader);
    }
    for (final hit in hits) {
      final epc = hit.epc.trim().toLowerCase();
      final gold = epc.isNotEmpty && (epc == target || highlights.contains(epc));
      final closeness = (hit.value.clamp(0, 100)) / 100;
      final dist = radius * (1 - closeness) * 0.86;
      final theta = hit.angle * math.pi / 180;
      final dot = center + Offset(math.sin(theta) * dist, -math.cos(theta) * dist);
      canvas.drawCircle(dot, gold ? 7 : 5.5, Paint()..color = gold ? const Color(0xFFE6C477) : const Color(0xFF4C8DFF));
      canvas.drawCircle(
        dot,
        gold ? 7 : 5.5,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
    }
  }

  @override
  bool shouldRepaint(_RadarPainter oldDelegate) {
    return oldDelegate.sweep != sweep ||
        oldDelegate.scanning != scanning ||
        oldDelegate.hits != hits ||
        oldDelegate.target != target;
  }
}
