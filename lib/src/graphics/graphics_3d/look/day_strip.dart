import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

/// The hour of a [TimeOfDayComponent]: the number, a strip of the whole day
/// to drag along — the sky's colours, the sun's way over it — and its
/// turning points to press.
class DayStrip extends StatelessWidget {
  const DayStrip({super.key, required this.field});

  /// The hour, and how it is written.
  final FieldEditorContext field;

  static String clock(double hour) {
    final minutes = (hour * 60).round() % (24 * 60);
    return '${'${minutes ~/ 60}'.padLeft(2, '0')}:'
        '${'${minutes % 60}'.padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final time = field.component as TimeOfDayComponent;
    final day = SunPath.daylight(latitude: time.latitude, day: time.day);
    void go(double hour) => field.onChanged(hour.clamp(0.0, 23.999));
    Widget point(String label, double hour, IconData icon) => EditorChip(
      label: label,
      icon: icon,
      tooltip: clock(hour),
      selected: (time.hour - hour).abs() < 0.02,
      onTap: () => go(hour),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field.editors.forField(field.field)?.call(field) ??
            const SizedBox.shrink(),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, box) {
            void at(Offset position) =>
                go(position.dx / math.max(box.maxWidth, 1) * 24);
            return Semantics(
              label: 'Time of day',
              value: clock(time.hour),
              slider: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => at(d.localPosition),
                onHorizontalDragUpdate: (d) => at(d.localPosition),
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: CustomPaint(
                    size: Size(box.maxWidth, 52),
                    painter: _DayPainter(
                      hour: time.hour,
                      latitude: time.latitude,
                      day: time.day,
                      ink: EditorTheme.textPrimary,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 4),
        Wrap(
          runSpacing: 4,
          children: [
            if (day != null)
              point('Sunrise', day.rise, Icons.wb_twilight_rounded),
            point('Noon', 12, Icons.wb_sunny_outlined),
            if (day != null)
              point('Sunset', day.set, Icons.wb_twilight_rounded),
            point('Midnight', 0, Icons.nightlight_outlined),
          ],
        ),
      ],
    );
  }
}

/// The day from midnight to midnight.
class _DayPainter extends CustomPainter {
  _DayPainter({
    required this.hour,
    required this.latitude,
    required this.day,
    required this.ink,
  });

  final double hour, latitude, day;
  final Color ink;

  static const _night = Color(0xFF0B1026);
  static const _dawn = Color(0xFFD9773F);
  static const _low = Color(0xFF8FB7DE);
  static const _high = Color(0xFF4F8FD6);

  /// The sky's colour with the sun [up] (its height's sine).
  static Color skyAt(double up) => switch (up) {
    < -0.2 => _night,
    < 0.02 => Color.lerp(_night, _dawn, (up + 0.2) / 0.22)!,
    < 0.2 => Color.lerp(_dawn, _low, (up - 0.02) / 0.18)!,
    _ => Color.lerp(_low, _high, ((up - 0.2) / 0.6).clamp(0, 1))!,
  };

  double _up(double hour, Vector3 into) {
    SunPath.sun(hour, into, latitude: latitude, day: day);
    return -into.y;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final at = Vector3.zero();
    final area = Offset.zero & size;
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(area, const Radius.circular(4)));
    const pieces = 48;
    canvas.drawRect(
      area,
      Paint()
        ..shader = LinearGradient(
          colors: [
            for (var i = 0; i <= pieces; i++) skyAt(_up(i / pieces * 24, at)),
          ],
          stops: [for (var i = 0; i <= pieces; i++) i / pieces],
        ).createShader(area),
    );
    // The ground, and the sun's way over and under it.
    final level = size.height * 0.62;
    double y(double up) => level - up * size.height * 0.5;
    final way = Path();
    for (var i = 0; i <= pieces; i++) {
      final x = i / pieces * size.width, up = _up(i / pieces * 24, at);
      i == 0 ? way.moveTo(x, y(up)) : way.lineTo(x, y(up));
    }
    canvas
      ..drawRect(
        Rect.fromLTRB(0, level, size.width, size.height),
        Paint()..color = const Color(0x66000000),
      )
      ..drawPath(
        way,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = const Color(0x99FFFFFF),
      );
    for (final h in const [6, 12, 18]) {
      final x = h / 24 * size.width;
      canvas.drawLine(
        Offset(x, size.height - 5),
        Offset(x, size.height),
        Paint()..color = const Color(0x99FFFFFF),
      );
    }
    final x = hour / 24 * size.width, up = _up(hour, at);
    canvas
      ..drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = ink
          ..strokeWidth = 1.5,
      )
      ..drawCircle(
        Offset(x, y(up)),
        6,
        Paint()
          ..color = up > 0 ? const Color(0xFFFFE08A) : const Color(0xFFC8D2E8),
      )
      ..drawCircle(
        Offset(x, y(up)),
        6,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0xAA000000),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_DayPainter old) =>
      old.hour != hour ||
      old.latitude != latitude ||
      old.day != day ||
      old.ink != ink;
}
