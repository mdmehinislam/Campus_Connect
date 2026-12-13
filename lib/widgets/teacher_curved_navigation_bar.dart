import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../utils/app_colors.dart';

/// Teacher-only curved bottom navigation.
///
/// Destination order, labels, icons, indexes and callbacks are intentionally
/// kept identical to the existing shared navigation bar.
class TeacherCurvedNavigationBar extends StatefulWidget {
  const TeacherCurvedNavigationBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;

  static const List<(IconData, IconData, String)> destinations = [
    (Icons.home_outlined, Icons.home, 'Home'),
    (Icons.calendar_today_outlined, Icons.calendar_today, 'Routine'),
    (Icons.forum_outlined, Icons.forum_rounded, 'Community'),
    (Icons.notifications_none_outlined, Icons.notifications, 'Notices'),
    (Icons.person_outline, Icons.person, 'Profile'),
  ];

  @override
  State<TeacherCurvedNavigationBar> createState() =>
      _TeacherCurvedNavigationBarState();
}

class _TeacherCurvedNavigationBarState extends State<TeacherCurvedNavigationBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _position;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value: 1,
    );
    _position = AlwaysStoppedAnimation(widget.currentIndex.toDouble());
  }

  @override
  void didUpdateWidget(covariant TeacherCurvedNavigationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex == widget.currentIndex) return;

    final from = _position.value;
    _position = Tween<double>(
      begin: from,
      end: widget.currentIndex.toDouble(),
    ).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1.0);
    final itemCount = TeacherCurvedNavigationBar.destinations.length;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final labelSize = math.min(
            12.0,
            math.max(10.5, constraints.maxWidth / (itemCount * 12 * scale)),
          );

          return SizedBox(
            height: 72,
            child: AnimatedBuilder(
              animation: _position,
              builder: (context, _) {
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _CurvedNavigationPainter(
                          selectedPosition: _position.value,
                          itemCount: itemCount,
                        ),
                      ),
                    ),
                    Row(
                      children: List.generate(itemCount, (index) {
                        final selected = widget.currentIndex == index;
                        final item =
                            TeacherCurvedNavigationBar.destinations[index];
                        const accent = AppColors.primaryBlue;

                        return Expanded(
                          child: InkWell(
                            onTap: () => widget.onTap(index),
                            borderRadius: BorderRadius.circular(18),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 5,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AnimatedSlide(
                                    duration: const Duration(milliseconds: 220),
                                    curve: Curves.easeOutCubic,
                                    offset: selected
                                        ? const Offset(0, -0.06)
                                        : Offset.zero,
                                    child: AnimatedScale(
                                      duration:
                                          const Duration(milliseconds: 220),
                                      curve: Curves.easeOutCubic,
                                      scale: selected ? 1.06 : 1,
                                      child: Icon(
                                        selected ? item.$2 : item.$1,
                                        size: 22,
                                        color: selected
                                            ? accent
                                            : Colors.grey.shade700,
                                        weight: selected ? 600 : 400,
                                        grade: selected ? 100 : 0,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      item.$3,
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: labelSize,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: selected
                                            ? accent
                                            : Colors.grey.shade700,
                                        height: 1.15,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _CurvedNavigationPainter extends CustomPainter {
  const _CurvedNavigationPainter({
    required this.selectedPosition,
    required this.itemCount,
  });

  final double selectedPosition;
  final int itemCount;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || itemCount <= 0) return;

    final paint = Paint()..color = Colors.white;
    final itemWidth = size.width / itemCount;
    final clampedPosition = selectedPosition.clamp(0.0, itemCount - 1.0);
    final centerX = itemWidth * (clampedPosition + 0.5);
    final shoulder = math.min(24.0, itemWidth * 0.30);
    final concave = math.min(8.0, size.height * 0.16);

    final path = Path()
      ..moveTo(0, 12)
      ..lineTo(centerX - shoulder - 8, 12)
      ..cubicTo(
        centerX - shoulder * 0.45,
        12,
        centerX - shoulder * 0.55,
        concave,
        centerX - shoulder * 0.20,
        concave,
      )
      ..cubicTo(
        centerX - shoulder * 0.05,
        concave,
        centerX + shoulder * 0.05,
        concave,
        centerX + shoulder * 0.20,
        concave,
      )
      ..cubicTo(
        centerX + shoulder * 0.55,
        concave,
        centerX + shoulder * 0.45,
        12,
        centerX + shoulder + 8,
        12,
      )
      ..lineTo(size.width, 12)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _CurvedNavigationPainter oldDelegate) {
    return oldDelegate.selectedPosition != selectedPosition ||
        oldDelegate.itemCount != itemCount;
  }
}
