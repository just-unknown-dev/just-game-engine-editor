import 'package:flutter/material.dart';
import 'package:just_editor_core/host.dart';

/// A stable colour for a piece of work's name, so it is the same in the
/// bar, the table, the flame view and the next frame.
Color pieceColor(String name) {
  const palette = [
    Color(0xFF7DE6B1),
    Color(0xFF7DD8E0),
    Color(0xFFFFC86B),
    Color(0xFFD9A7FF),
    Color(0xFFF5746F),
    Color(0xFF6FA8F5),
    Color(0xFFE6C36B),
    Color(0xFF9BE37D),
  ];
  // Not hashCode: that differs from one run of the editor to the next.
  var sum = 0;
  for (final unit in name.codeUnits) {
    sum = (sum * 31 + unit) & 0x3fffffff;
  }
  return palette[sum % palette.length];
}

/// `1.24 ms`, with as many places as say something.
String milliseconds(double ms) =>
    '${ms.toStringAsFixed(ms.abs() < 0.1 ? 3 : 2)} ms';

/// `12.4 MB`.
String megabytes(int bytes) => bytes < 1024 * 100
    ? '${(bytes / 1024).toStringAsFixed(1)} KB'
    : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

/// A name and its number, in a toolbar.
class ProfilerFigure extends StatelessWidget {
  const ProfilerFigure(this.label, this.value, {super.key, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 10),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label ',
            style: TextStyle(color: EditorTheme.textMuted),
          ),
          TextSpan(
            text: value,
            style: TextStyle(
              color: color ?? EditorTheme.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
      style: const TextStyle(
        fontSize: 10,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    ),
  );
}

/// A thin bar filled as far as [share] of one.
class ProfilerBar extends StatelessWidget {
  const ProfilerBar({
    super.key,
    required this.share,
    required this.color,
    this.height = 4,
  });

  final double share;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(height / 2),
    child: SizedBox(
      height: height,
      child: ColoredBox(
        color: EditorTheme.surfaceDarkest,
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: share.isFinite ? share.clamp(0.0, 1.0) : 0,
            heightFactor: 1,
            child: ColoredBox(color: color),
          ),
        ),
      ),
    ),
  );
}
