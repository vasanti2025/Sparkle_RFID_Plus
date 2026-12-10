import 'package:flutter/material.dart';

/// Placeholder cards with a moving gradient while a list is still loading.
class SkeletonList extends StatefulWidget {
  const SkeletonList({
    super.key,
    this.count = 6,
    this.padding = const EdgeInsets.fromLTRB(12, 8, 12, 16),
    this.shrinkWrap = false,
  });

  final int count;
  final EdgeInsetsGeometry padding;
  final bool shrinkWrap;

  @override
  State<SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<SkeletonList> with SingleTickerProviderStateMixin {
  late final AnimationController _shift = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _shift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _shift,
      builder: (context, _) {
        return ListView.builder(
          shrinkWrap: widget.shrinkWrap,
          physics: widget.shrinkWrap ? const NeverScrollableScrollPhysics() : const AlwaysScrollableScrollPhysics(),
          padding: widget.padding,
          itemCount: widget.count,
          itemBuilder: (context, index) => _SkeletonCard(shift: _shift.value),
        );
      },
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard({required this.shift});

  final double shift;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2DDD1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _line(0.52, 16),
          const SizedBox(height: 10),
          _line(0.78, 11),
          const SizedBox(height: 8),
          _line(0.4, 11),
          const SizedBox(height: 14),
          _line(1, 11),
        ],
      ),
    );
  }

  Widget _line(double width, double height) {
    final travel = (shift * 2) - 1;
    return FractionallySizedBox(
      widthFactor: width,
      alignment: Alignment.centerLeft,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          gradient: LinearGradient(
            begin: Alignment(travel - 1.2, 0),
            end: Alignment(travel + 1.2, 0),
            colors: const [
              Color(0xFFE6E1D6),
              Color(0xFFF8F6F1),
              Color(0xFFD9D3C6),
              Color(0xFFF8F6F1),
              Color(0xFFE6E1D6),
            ],
            stops: const [0, 0.35, 0.5, 0.65, 1],
          ),
        ),
      ),
    );
  }
}
