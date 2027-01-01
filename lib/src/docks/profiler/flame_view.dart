import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine.dart';

import 'frame_capture.dart';
import 'profiler_look.dart';

/// One frame laid out in time: each piece of work as long as it took, over
/// the pieces inside it. The wheel zooms about the pointer, a drag moves
/// along, a click picks a piece for the graph above.
class FlameView extends StatefulWidget {
  const FlameView({super.key, required this.frame, required this.capture});

  final ProfileFrame frame;
  final FrameCapture capture;

  @override
  State<FlameView> createState() => FlameViewState();
}

/// The part of the frame a [FlameView] shows.
class FlameViewState extends State<FlameView> {
  /// The height of a row, and of the times along the top.
  static const double rowHeight = 19, rulerHeight = 16;

  // The stretch shown, in milliseconds; null for the whole frame.
  (double, double)? _shown;
  ProfileSpan? _hovered;
  double _width = 1;

  double get _end => math.max(
    0.001,
    widget.frame.spans.fold(0.0, (end, s) => math.max(end, s.endMs)),
  );

  /// The stretch of the frame shown: from, to, in milliseconds.
  (double, double) get shown => _shown ?? (0, _end);

  @override
  void didUpdateWidget(FlameView old) {
    super.didUpdateWidget(old);
    if (!identical(old.frame, widget.frame)) _hovered = null;
  }

  double _timeAt(double x) {
    final (from, to) = shown;
    return from + x / _width * (to - from);
  }

  ProfileSpan? _spanAt(Offset at) {
    final depth = ((at.dy - rulerHeight) / rowHeight).floor();
    final ms = _timeAt(at.dx);
    final (from, to) = shown;
    // A hair's width still answers to the pointer.
    final slack = (to - from) / _width;
    for (final span in widget.frame.spans) {
      if (span.depth == depth &&
          ms >= span.startMs - slack &&
          ms <= span.endMs + slack) {
        return span;
      }
    }
    return null;
  }

  void _zoom(double x, double by) {
    final (from, to) = shown;
    final at = _timeAt(x);
    final length = ((to - from) * by).clamp(0.02, _end);
    if (length >= _end) return setState(() => _shown = null);
    final start = (at - x / _width * length).clamp(0.0, _end - length);
    setState(() => _shown = (start, start + length));
  }

  void _move(double dx) {
    final (from, to) = shown;
    final length = to - from;
    if (length >= _end) return;
    final start = (from - dx / _width * length).clamp(0.0, _end - length);
    setState(() => _shown = (start, start + length));
  }

  @override
  Widget build(BuildContext context) {
    final frame = widget.frame;
    final deepest = frame.spans.fold(0, (d, s) => math.max(d, s.depth));
    final height = rulerHeight + (deepest + 1) * rowHeight + 4;
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              _width = math.max(1, box.maxWidth);
              return SingleChildScrollView(
                child: Listener(
                  onPointerSignal: (signal) {
                    if (signal is! PointerScrollEvent) return;
                    GestureBinding.instance.pointerSignalResolver.register(
                      signal,
                      (_) => _zoom(
                        signal.localPosition.dx,
                        math.exp(signal.scrollDelta.dy / 400),
                      ),
                    );
                  },
                  child: MouseRegion(
                    cursor: _hovered == null
                        ? MouseCursor.defer
                        : SystemMouseCursors.click,
                    onHover: (e) {
                      final span = _spanAt(e.localPosition);
                      if (!identical(span, _hovered)) {
                        setState(() => _hovered = span);
                      }
                    },
                    onExit: (_) => setState(() => _hovered = null),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) =>
                          widget.capture.piece = _spanAt(d.localPosition)?.name,
                      onHorizontalDragUpdate: (d) => _move(d.delta.dx),
                      child: CustomPaint(
                        size: Size(_width, math.max(height, box.maxHeight)),
                        painter: _FlamePainter(
                          frame: frame,
                          shown: shown,
                          picked: widget.capture.piece,
                          hovered: _hovered,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        _said(),
      ],
    );
  }

  /// What is known of the piece under the pointer, or of the one picked.
  Widget _said() {
    final frame = widget.frame;
    final span =
        _hovered ??
        frame.spans.where((s) => s.name == widget.capture.piece).firstOrNull;
    final String text;
    if (span == null) {
      text =
          '${frame.steps} ${frame.steps == 1 ? 'step' : 'steps'} · the wheel '
          'zooms, a drag moves along, a click picks a piece for the graph';
    } else {
      final share = frame.workMs <= 0 ? 0 : span.ms / frame.workMs * 100;
      final times = frame.spans.where((s) => s.name == span.name).length;
      text = [
        span.name,
        milliseconds(span.ms),
        '${share.toStringAsFixed(1)}% of the frame',
        'from ${milliseconds(span.startMs)}',
        if (times > 1)
          '$times times, ${milliseconds(frame.msOf(span.name))} together',
      ].join(' · ');
    }
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      color: EditorTheme.surfaceDarker,
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: span == null
                    ? EditorTheme.textMuted
                    : EditorTheme.textPrimary,
                fontSize: 10,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (_shown != null)
            EditorIconButton(
              icon: Icons.zoom_out_map_rounded,
              tooltip: 'Show the whole frame',
              size: 20,
              iconSize: 14,
              onTap: () => setState(() => _shown = null),
            ),
        ],
      ),
    );
  }
}

class _FlamePainter extends CustomPainter {
  _FlamePainter({
    required this.frame,
    required this.shown,
    required this.picked,
    required this.hovered,
  });

  final ProfileFrame frame;
  final (double, double) shown;
  final String? picked;
  final ProfileSpan? hovered;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..clipRect(Offset.zero & size)
      ..drawRect(
        Offset.zero & size,
        Paint()..color = EditorTheme.surfaceDarkest,
      );
    final (from, to) = shown;
    double x(double ms) => (ms - from) / (to - from) * size.width;
    _ruler(canvas, size, x);

    const top = FlameViewState.rulerHeight, row = FlameViewState.rowHeight;
    // Between the engine's pieces Flutter builds and lays out the app's own
    // widgets: a gap that would look like nothing.
    var end = 0.0;
    for (final span in frame.spans) {
      if (span.depth > 0) continue;
      final left = math.max(x(end), 0.0);
      final right = math.min(x(span.startMs), size.width);
      if (end > 0 && right - left > 60) {
        TextPainter(
            text: TextSpan(
              text: 'widgets  ${milliseconds(span.startMs - end)}',
              style: TextStyle(color: EditorTheme.textMuted, fontSize: 10),
            ),
            textDirection: TextDirection.ltr,
            maxLines: 1,
            ellipsis: '…',
          )
          ..layout(maxWidth: right - left - 8)
          ..paint(canvas, Offset(left + 4, top + 3))
          ..dispose();
      }
      end = math.max(end, span.endMs);
    }

    final fill = Paint();
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = EditorTheme.textBright;
    for (final span in frame.spans) {
      final left = x(span.startMs), right = x(span.endMs);
      if (right < 0 || left > size.width) continue;
      final rect = Rect.fromLTRB(
        left,
        top + span.depth * row,
        math.max(left + 1, right - 0.5),
        top + (span.depth + 1) * row - 1,
      );
      final dim = picked != null && picked != span.name;
      fill.color = pieceColor(span.name).withValues(alpha: dim ? 0.35 : 0.9);
      canvas.drawRect(rect, fill);
      if (identical(span, hovered) || picked == span.name) {
        canvas.drawRect(rect.deflate(0.75), edge);
      }
      // The name stays in sight when its beginning is scrolled away.
      final start = math.max(left, 0.0) + 4;
      final room = math.min(right, size.width) - start - 2;
      if (room < 18) continue;
      TextPainter(
          text: TextSpan(
            text: '${span.name}  ${milliseconds(span.ms)}',
            style: TextStyle(
              color: dim ? EditorTheme.textSecondary : const Color(0xE6101418),
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…',
        )
        ..layout(maxWidth: room)
        ..paint(canvas, Offset(start, rect.top + 3))
        ..dispose();
    }
  }

  void _ruler(Canvas canvas, Size size, double Function(double ms) x) {
    final (from, to) = shown;
    // About a mark each 90 pixels, at 1, 2 or 5 of something.
    final rough = (to - from) / math.max(1, size.width / 90);
    final ten = math.pow(10, (math.log(rough) / math.ln10).floor()).toDouble();
    final step = [
      1.0,
      2.0,
      5.0,
      10.0,
    ].map((n) => n * ten).firstWhere((s) => s >= rough, orElse: () => ten * 10);
    final line = Paint()..color = EditorTheme.border;
    for (var ms = (from / step).ceil() * step; ms <= to; ms += step) {
      final at = x(ms);
      canvas.drawLine(Offset(at, 0), Offset(at, size.height), line);
      TextPainter(
          text: TextSpan(
            text:
                '${ms.toStringAsFixed(step >= 1
                    ? 0
                    : step >= 0.1
                    ? 1
                    : 2)} ms',
            style: TextStyle(color: EditorTheme.textMuted, fontSize: 9),
          ),
          textDirection: TextDirection.ltr,
        )
        ..layout()
        ..paint(canvas, Offset(at + 3, 2))
        ..dispose();
    }
  }

  @override
  bool shouldRepaint(_FlamePainter old) =>
      !identical(old.frame, frame) ||
      old.shown != shown ||
      old.picked != picked ||
      !identical(old.hovered, hovered);
}
