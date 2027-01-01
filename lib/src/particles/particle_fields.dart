import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show ParticleAtlasData;

// The particle window's own fields: a range as one value or a random one
// between two, three numbers along x, y and z, a curve over a particle's
// life, a gradient of colours, and the built-in sprites to pick from.

/// A number between [ParticleRange.min] and [ParticleRange.max]: one value,
/// or — with the shuffle on — a random one between two.
class ParticleRangeField extends StatelessWidget {
  /// A field for [range].
  const ParticleRangeField({
    super.key,
    required this.range,
    required this.onChanged,
    this.decimals = 2,
    this.min,
    this.unit = '',
  });

  /// What it shows.
  final ParticleRange range;

  /// Told the range kept.
  final ValueChanged<ParticleRange> onChanged;

  /// Decimals each number is written with.
  final int decimals;

  /// The lowest either end may be; none when null.
  final double? min;

  /// Written after the numbers: `s`, `m`, `°`.
  final String unit;

  double _clamped(double v) => min == null ? v : math.max(min!, v);

  @override
  Widget build(BuildContext context) {
    final random = !range.isConstant;
    final unitText = unit.isEmpty
        ? null
        : Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              unit,
              style: TextStyle(color: EditorTheme.textMuted, fontSize: 11),
            ),
          );
    return Row(
      children: [
        Expanded(
          child: MiniNumberField(
            key: ValueKey('min:${range.min}'),
            value: range.min,
            fractionDigits: decimals,
            onSubmitted: (v) {
              final x = _clamped(v);
              onChanged(random ? range.copyWith(min: x) : ParticleRange(x));
            },
          ),
        ),
        if (random) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '–',
              style: TextStyle(color: EditorTheme.textMuted, fontSize: 11),
            ),
          ),
          Expanded(
            child: MiniNumberField(
              key: ValueKey('max:${range.max}'),
              value: range.max,
              fractionDigits: decimals,
              onSubmitted: (v) => onChanged(range.copyWith(max: _clamped(v))),
            ),
          ),
        ],
        ?unitText,
        EditorIconButton(
          icon: random ? Icons.shuffle : Icons.trending_flat,
          tooltip: random
              ? 'Random between two: make it one value'
              : 'One value: make it random between two',
          isActive: random,
          iconSize: 14,
          size: 24,
          onTap: () => onChanged(
            random
                ? ParticleRange(range.min)
                : ParticleRange(range.min, range.min == 0 ? 1 : range.min * 2),
          ),
        ),
      ],
    );
  }
}

/// Three numbers along x, y and z, each in its axis's colour.
class ParticleVectorField extends StatelessWidget {
  /// A field for [value].
  const ParticleVectorField({
    super.key,
    required this.value,
    required this.onChanged,
    this.decimals = 2,
  });

  /// What it shows.
  final (double, double, double) value;

  /// Told the value kept.
  final ValueChanged<(double, double, double)> onChanged;

  /// Decimals each number is written with.
  final int decimals;

  @override
  Widget build(BuildContext context) {
    final (x, y, z) = value;
    Widget axis(int i, String letter, double v) => Expanded(
      child: Padding(
        padding: EdgeInsets.only(left: i == 0 ? 0 : 4),
        child: Row(
          children: [
            Text(
              letter,
              style: TextStyle(
                color: AxesFieldRow.axisColors[i],
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 3),
            Expanded(
              child: MiniNumberField(
                key: ValueKey('$letter:$v'),
                value: v,
                fractionDigits: decimals,
                onSubmitted: (n) => onChanged(switch (i) {
                  0 => (n, y, z),
                  1 => (x, n, z),
                  _ => (x, y, n),
                }),
              ),
            ),
          ],
        ),
      ),
    );
    return Row(children: [axis(0, 'X', x), axis(1, 'Y', y), axis(2, 'Z', z)]);
  }
}

/// A shape to give a curve at once.
final class ParticleCurveShape {
  const ParticleCurveShape(this.label, this.curve);

  /// Its name.
  final String label;

  /// The curve.
  final ParticleCurve curve;

  /// The shapes a curve's menu offers.
  static const List<ParticleCurveShape> all = [
    ParticleCurveShape('Constant', ParticleCurve.one),
    ParticleCurveShape('Fade out', ParticleCurve.fadeOut),
    ParticleCurveShape('Fade in', ParticleCurve([(0, 0), (1, 1)])),
    ParticleCurveShape('Grow', ParticleCurve([(0, 0.5), (1, 2)])),
    ParticleCurveShape('Pop', ParticleCurve([(0, 0), (0.15, 1), (1, 0.6)])),
    ParticleCurveShape(
      'In and out',
      ParticleCurve([(0, 0), (0.2, 1), (0.8, 1), (1, 0)]),
    ),
  ];
}

/// A value over a particle's life (0 at birth, 1 at death): its keys joined
/// by straight lines, to drag. Double-click adds a key (or takes one
/// away); a key picked shows its time and value to type.
///
/// While a key is dragged [onPreview] is told each curve passed through,
/// then [onChanged] the one let go.
class ParticleCurveEditor extends StatefulWidget {
  /// An editor of [curve].
  const ParticleCurveEditor({
    super.key,
    required this.curve,
    required this.onChanged,
    this.onPreview,
    this.onPreviewEnd,
    this.height = 76,
  });

  /// What it shows.
  final ParticleCurve curve;

  /// Told the curve kept: one undo step.
  final ValueChanged<ParticleCurve> onChanged;

  /// Told each curve a drag passes through.
  final ValueChanged<ParticleCurve>? onPreview;

  /// Told a drag was let go without a change.
  final VoidCallback? onPreviewEnd;

  /// How tall the graph is.
  final double height;

  @override
  State<ParticleCurveEditor> createState() => ParticleCurveEditorState();
}

/// The state of a [ParticleCurveEditor]; public for tests.
class ParticleCurveEditorState extends State<ParticleCurveEditor> {
  /// The key picked, or null.
  int? get selected => _selected;
  int? _selected;

  // Being dragged: the keys as they are now, the key, and the range the
  // graph showed when the drag began (held, so it doesn't slide away).
  List<(double, double)>? _drag;
  int? _dragging;
  (double, double)? _frozen;

  List<(double, double)> get _keys => _drag ?? widget.curve.keys;

  /// The values the graph spans: 0 to 1 at least, and every key with room.
  static (double, double) rangeOf(List<(double, double)> keys) {
    var lo = 0.0, hi = 1.0;
    for (final (_, v) in keys) {
      lo = math.min(lo, v);
      hi = math.max(hi, v);
    }
    final pad = (hi - lo) * 0.1;
    return (lo == 0 ? 0 : lo - pad, hi + pad);
  }

  (double, double) get _range => _frozen ?? rangeOf(_keys);

  static const double _inset = 6;

  Offset _at(Size size, double t, double v) {
    final (lo, hi) = _range;
    final w = size.width - _inset * 2, h = size.height - _inset * 2;
    return Offset(
      _inset + t * w,
      _inset + (1 - (v - lo) / math.max(1e-9, hi - lo)) * h,
    );
  }

  (double, double) _valueAt(Size size, Offset p) {
    final (lo, hi) = _range;
    final w = size.width - _inset * 2, h = size.height - _inset * 2;
    final t = ((p.dx - _inset) / w).clamp(0.0, 1.0);
    final v = lo + (1 - ((p.dy - _inset) / h).clamp(0.0, 1.0)) * (hi - lo);
    return (t, v);
  }

  int? _keyNear(Size size, Offset p) {
    final keys = _keys;
    int? best;
    var bestD = 10.0;
    for (var i = 0; i < keys.length; i++) {
      final d = (_at(size, keys[i].$1, keys[i].$2) - p).distance;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  static double _round(double v) => (v * 1000).roundToDouble() / 1000;

  void _commit(List<(double, double)> keys) =>
      widget.onChanged(widget.curve.copyWith(keys: keys));

  void _add(Size size, Offset p) {
    final (t, _) = _valueAt(size, p);
    final keys = [...widget.curve.keys, (_round(t), _round(widget.curve.at(t)))]
      ..sort((a, b) => a.$1.compareTo(b.$1));
    setState(() => _selected = keys.indexWhere((k) => k.$1 == _round(t)));
    _commit(keys);
  }

  void _remove(int i) {
    final keys = [...widget.curve.keys];
    if (keys.length <= 1) return;
    keys.removeAt(i);
    setState(() => _selected = null);
    _commit(keys);
  }

  void _setKey(int i, (double, double) key) {
    final keys = [...widget.curve.keys];
    keys[i] = (key.$1.clamp(0.0, 1.0), key.$2);
    keys.sort((a, b) => a.$1.compareTo(b.$1));
    _commit(keys);
  }

  @override
  Widget build(BuildContext context) {
    final keys = _keys;
    final selected = _selected != null && _selected! < keys.length
        ? _selected
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: widget.height,
          child: LayoutBuilder(
            builder: (context, c) {
              final size = Size(c.maxWidth, c.maxHeight);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) =>
                    setState(() => _selected = _keyNear(size, d.localPosition)),
                onDoubleTapDown: (d) {
                  final near = _keyNear(size, d.localPosition);
                  if (near != null) {
                    _remove(near);
                  } else {
                    _add(size, d.localPosition);
                  }
                },
                onPanStart: (d) {
                  final near = _keyNear(size, d.localPosition);
                  if (near == null) return;
                  setState(() {
                    _selected = near;
                    _dragging = near;
                    _drag = [...widget.curve.keys];
                    _frozen = rangeOf(_drag!);
                  });
                },
                onPanUpdate: (d) {
                  final i = _dragging, drag = _drag;
                  if (i == null || drag == null) return;
                  var (t, v) = _valueAt(size, d.localPosition);
                  // Kept between its neighbours: the keys stay in order.
                  final before = i > 0 ? drag[i - 1].$1 : 0.0;
                  final after = i < drag.length - 1 ? drag[i + 1].$1 : 1.0;
                  t = t.clamp(before, after);
                  setState(() => drag[i] = (_round(t), _round(v)));
                  widget.onPreview?.call(ParticleCurve([...drag]));
                },
                onPanEnd: (_) {
                  final drag = _drag;
                  setState(() {
                    _drag = null;
                    _dragging = null;
                    _frozen = null;
                  });
                  if (drag == null) return;
                  final next = ParticleCurve(drag);
                  if (next == widget.curve) {
                    widget.onPreviewEnd?.call();
                  } else {
                    widget.onChanged(next);
                  }
                },
                child: CustomPaint(
                  painter: _CurvePainter(
                    keys: keys,
                    range: _range,
                    selected: selected,
                    at: _at,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            if (selected != null) ...[
              Text(
                'Life',
                style: TextStyle(color: EditorTheme.textMuted, fontSize: 10),
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 56,
                child: MiniNumberField(
                  key: ValueKey('t$selected:${keys[selected].$1}'),
                  value: keys[selected].$1,
                  fractionDigits: 2,
                  onSubmitted: (t) => _setKey(selected, (t, keys[selected].$2)),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'Value',
                style: TextStyle(color: EditorTheme.textMuted, fontSize: 10),
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 64,
                child: MiniNumberField(
                  key: ValueKey('v$selected:${keys[selected].$2}'),
                  value: keys[selected].$2,
                  fractionDigits: 2,
                  onSubmitted: (v) => _setKey(selected, (keys[selected].$1, v)),
                ),
              ),
              EditorIconButton(
                icon: Icons.delete_outline,
                tooltip: 'Take this key away (or double-click it)',
                iconSize: 14,
                size: 24,
                onTap: keys.length > 1 ? () => _remove(selected) : null,
              ),
            ] else
              Expanded(
                child: Text(
                  'Drag a key · double-click to add or take one away',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: EditorTheme.textMuted, fontSize: 10),
                ),
              ),
            if (selected != null) const Spacer(),
            SizedBox(
              width: 104,
              child: EditorDropdown<int>(
                value: null,
                hint: 'Shape…',
                tooltip: 'Gives the curve a shape at once',
                options: [
                  for (var i = 0; i < ParticleCurveShape.all.length; i++)
                    EditorDropdownOption(
                      value: i,
                      label: ParticleCurveShape.all[i].label,
                    ),
                ],
                onChanged: (i) {
                  setState(() => _selected = null);
                  widget.onChanged(ParticleCurveShape.all[i].curve);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

final class _CurvePainter extends CustomPainter {
  _CurvePainter({
    required this.keys,
    required this.range,
    required this.selected,
    required this.at,
  });

  final List<(double, double)> keys;
  final (double, double) range;
  final int? selected;
  final Offset Function(Size size, double t, double v) at;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(4)),
      Paint()..color = InspectorField.fill,
    );
    final grid = Paint()
      ..color = EditorTheme.textPrimary.withValues(alpha: 0.07)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final x = at(size, i / 4, 0).dx;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    final (lo, hi) = range;
    // The lines at 0 and 1: none, and as made.
    final baseline = Paint()
      ..color = EditorTheme.textPrimary.withValues(alpha: 0.16)
      ..strokeWidth = 1;
    for (final v in const [0.0, 1.0]) {
      if (v < lo || v > hi) continue;
      final y = at(size, 0, v).dy;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), baseline);
    }
    final label = TextPainter(
      text: TextSpan(
        text: _format(hi),
        style: TextStyle(color: EditorTheme.textMuted, fontSize: 9),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, const Offset(4, 2));
    if (lo != 0) {
      final low = TextPainter(
        text: TextSpan(
          text: _format(lo),
          style: TextStyle(color: EditorTheme.textMuted, fontSize: 9),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      low.paint(canvas, Offset(4, size.height - low.height - 2));
    }
    if (keys.isEmpty) return;
    final path = Path();
    final first = at(size, 0, keys.first.$2);
    path.moveTo(first.dx, first.dy);
    for (final (t, v) in keys) {
      final p = at(size, t, v);
      path.lineTo(p.dx, p.dy);
    }
    final last = at(size, 1, keys.last.$2);
    path.lineTo(last.dx, last.dy);
    canvas.drawPath(
      path,
      Paint()
        ..color = EditorTheme.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    for (var i = 0; i < keys.length; i++) {
      final p = at(size, keys[i].$1, keys[i].$2);
      final r = Rect.fromCenter(center: p, width: 7, height: 7);
      canvas.drawRect(
        r,
        Paint()
          ..color = i == selected ? EditorTheme.accent : InspectorField.fill,
      );
      canvas.drawRect(
        r,
        Paint()
          ..color = i == selected ? Colors.white : EditorTheme.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }
  }

  static String _format(double v) =>
      v.abs() >= 10 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.keys != keys || old.range != range || old.selected != selected;
}

/// Colours over time: a bar of the gradient over a checkerboard (its
/// alpha shows), its keys as markers under it to pick and drag. A key
/// picked shows its colour — the editor's colour picker, alpha too — and
/// time; double-click on the bar adds one there, on a marker takes it away.
class ParticleGradientEditor extends StatefulWidget {
  /// An editor of [gradient].
  const ParticleGradientEditor({
    super.key,
    required this.gradient,
    required this.onChanged,
    this.onPreview,
    this.onPreviewEnd,
    this.title,
  });

  /// What it shows.
  final ParticleGradient gradient;

  /// Told the gradient kept: one undo step.
  final ValueChanged<ParticleGradient> onChanged;

  /// Told each gradient a drag or the picker passes through.
  final ValueChanged<ParticleGradient>? onPreview;

  /// Told the drag or picker ended.
  final VoidCallback? onPreviewEnd;

  /// What the colour picker says it is for.
  final String? title;

  @override
  State<ParticleGradientEditor> createState() => ParticleGradientEditorState();
}

/// The state of a [ParticleGradientEditor]; public for tests.
class ParticleGradientEditorState extends State<ParticleGradientEditor> {
  /// The key picked: the first until another is.
  int get selected =>
      _selected.clamp(0, math.max(0, widget.gradient.keys.length - 1));
  int _selected = 0;

  List<(double, int)>? _drag;
  int? _dragging;

  List<(double, int)> get _keys => _drag ?? widget.gradient.keys;

  static const double _bar = 18, _markers = 12, _inset = 6;

  double _x(double width, double t) => _inset + t * (width - _inset * 2);
  double _t(double width, double x) =>
      ((x - _inset) / (width - _inset * 2)).clamp(0.0, 1.0);

  int? _markerNear(double width, Offset p) {
    final keys = _keys;
    int? best;
    var bestD = 8.0;
    for (var i = 0; i < keys.length; i++) {
      final d = (_x(width, keys[i].$1) - p.dx).abs();
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  static double _round(double v) => (v * 1000).roundToDouble() / 1000;

  void _set(int i, (double, int) key) {
    final keys = [...widget.gradient.keys];
    keys[i] = (key.$1.clamp(0.0, 1.0), key.$2);
    keys.sort((a, b) => a.$1.compareTo(b.$1));
    setState(() => _selected = keys.indexOf(key));
    widget.onChanged(ParticleGradient(keys));
  }

  void _add(double t) {
    final key = (_round(t), widget.gradient.at(t));
    final keys = [...widget.gradient.keys, key]
      ..sort((a, b) => a.$1.compareTo(b.$1));
    setState(() => _selected = keys.indexOf(key));
    widget.onChanged(ParticleGradient(keys));
  }

  void _remove(int i) {
    final keys = [...widget.gradient.keys];
    if (keys.length <= 1) return;
    keys.removeAt(i);
    setState(() => _selected = math.max(0, i - 1));
    widget.onChanged(ParticleGradient(keys));
  }

  @override
  Widget build(BuildContext context) {
    final keys = _keys;
    final sel = keys.isEmpty ? null : selected.clamp(0, keys.length - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: _bar + _markers,
          child: LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) {
                  final near = _markerNear(w, d.localPosition);
                  if (near != null) setState(() => _selected = near);
                },
                onDoubleTapDown: (d) {
                  final near = _markerNear(w, d.localPosition);
                  if (near != null && d.localPosition.dy > _bar) {
                    _remove(near);
                  } else {
                    _add(_t(w, d.localPosition.dx));
                  }
                },
                onHorizontalDragStart: (d) {
                  final near = _markerNear(w, d.localPosition);
                  if (near == null) return;
                  setState(() {
                    _selected = near;
                    _dragging = near;
                    _drag = [...widget.gradient.keys];
                  });
                },
                onHorizontalDragUpdate: (d) {
                  final i = _dragging, drag = _drag;
                  if (i == null || drag == null) return;
                  final before = i > 0 ? drag[i - 1].$1 : 0.0;
                  final after = i < drag.length - 1 ? drag[i + 1].$1 : 1.0;
                  final t = _t(w, d.localPosition.dx).clamp(before, after);
                  setState(() => drag[i] = (_round(t), drag[i].$2));
                  widget.onPreview?.call(ParticleGradient([...drag]));
                },
                onHorizontalDragEnd: (_) {
                  final drag = _drag;
                  setState(() {
                    _drag = null;
                    _dragging = null;
                  });
                  if (drag == null) return;
                  final next = ParticleGradient(drag);
                  if (next == widget.gradient) {
                    widget.onPreviewEnd?.call();
                  } else {
                    widget.onChanged(next);
                  }
                },
                child: CustomPaint(
                  painter: _GradientPainter(
                    keys: keys,
                    selected: sel,
                    bar: _bar,
                    inset: _inset,
                  ),
                ),
              );
            },
          ),
        ),
        if (sel != null) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              MiniColorField(
                key: ValueKey('c$sel:${keys[sel].$2}'),
                color: Color(keys[sel].$2),
                title: widget.title,
                onPreview: (c) {
                  final next = [...widget.gradient.keys];
                  next[sel] = (next[sel].$1, c.toARGB32());
                  widget.onPreview?.call(ParticleGradient(next));
                },
                onPreviewEnd: widget.onPreviewEnd,
                onChanged: (c) => _set(sel, (keys[sel].$1, c.toARGB32())),
              ),
              const SizedBox(width: 6),
              Text(
                'At',
                style: TextStyle(color: EditorTheme.textMuted, fontSize: 10),
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 56,
                child: MiniNumberField(
                  key: ValueKey('t$sel:${keys[sel].$1}'),
                  value: keys[sel].$1,
                  fractionDigits: 2,
                  onSubmitted: (t) => _set(sel, (t, keys[sel].$2)),
                ),
              ),
              const Spacer(),
              EditorIconButton(
                icon: Icons.add,
                tooltip:
                    'Add a key halfway to the next (or double-click '
                    'the bar)',
                iconSize: 14,
                size: 24,
                onTap: () {
                  final t = keys[sel].$1;
                  final next = sel < keys.length - 1 ? keys[sel + 1].$1 : 1.0;
                  _add(t == next ? math.min(1, t + 0.1) : (t + next) / 2);
                },
              ),
              EditorIconButton(
                icon: Icons.delete_outline,
                tooltip: 'Take this key away (or double-click its marker)',
                iconSize: 14,
                size: 24,
                onTap: keys.length > 1 ? () => _remove(sel) : null,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

final class _GradientPainter extends CustomPainter {
  _GradientPainter({
    required this.keys,
    required this.selected,
    required this.bar,
    required this.inset,
  });

  final List<(double, int)> keys;
  final int? selected;
  final double bar, inset;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(inset, 0, size.width - inset * 2, bar);
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(rect, const Radius.circular(3)));
    // A checkerboard, so alpha shows.
    const cell = 6.0;
    final light = Paint()..color = const Color(0xFF5A5A5A);
    final dark = Paint()..color = const Color(0xFF3A3A3A);
    for (var y = 0; y * cell < bar; y++) {
      for (var x = 0; x * cell < rect.width; x++) {
        canvas.drawRect(
          Rect.fromLTWH(rect.left + x * cell, y * cell, cell, cell),
          (x + y).isEven ? light : dark,
        );
      }
    }
    if (keys.isNotEmpty) {
      final colors = <Color>[
        Color(keys.first.$2),
        for (final (_, c) in keys) Color(c),
        Color(keys.last.$2),
      ];
      final stops = <double>[0, for (final (t, _) in keys) t, 1];
      canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(
            rect.centerLeft,
            rect.centerRight,
            colors,
            stops,
          ),
      );
    }
    canvas.restore();
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(3)),
      Paint()
        ..color = EditorTheme.border
        ..style = PaintingStyle.stroke,
    );
    for (var i = 0; i < keys.length; i++) {
      final x = inset + keys[i].$1 * (size.width - inset * 2);
      final picked = i == selected;
      final marker = Path()
        ..moveTo(x, bar + 1)
        ..lineTo(x + 5, bar + 7)
        ..lineTo(x + 5, size.height - 1)
        ..lineTo(x - 5, size.height - 1)
        ..lineTo(x - 5, bar + 7)
        ..close();
      canvas
        ..drawPath(marker, Paint()..color = Color(keys[i].$2).withAlpha(255))
        ..drawPath(
          marker,
          Paint()
            ..color = picked ? Colors.white : Colors.black54
            ..style = PaintingStyle.stroke
            ..strokeWidth = picked ? 1.6 : 1,
        );
    }
  }

  @override
  bool shouldRepaint(_GradientPainter old) =>
      old.keys != keys || old.selected != selected;
}

/// The built-in sprites as a grid of their pictures, the one used picked.
class ParticleSpriteGrid extends StatelessWidget {
  /// A grid with [sprite] picked.
  const ParticleSpriteGrid({
    super.key,
    required this.sprite,
    required this.onChanged,
  });

  /// The sprite's name, as effect files say it.
  final String sprite;

  /// Told the name picked.
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ui.Image?>(
    valueListenable: ParticleSpritePictures.atlas,
    builder: (context, atlas, _) {
      ParticleSpritePictures.make();
      return Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final MapEntry(key: name, value: cells)
              in ParticleSprites.byName.entries)
            Tooltip(
              message: name,
              child: InkWell(
                key: ValueKey('sprite:$name'),
                onTap: () => onChanged(name),
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: PreviewLook.backdrop,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: name == sprite
                          ? EditorTheme.accent
                          : EditorTheme.border,
                      width: name == sprite ? 2 : 1,
                    ),
                  ),
                  child: atlas == null
                      ? Center(
                          child: Text(
                            name.substring(0, math.min(2, name.length)),
                            style: TextStyle(
                              color: EditorTheme.textMuted,
                              fontSize: 10,
                            ),
                          ),
                        )
                      : CustomPaint(
                          painter: _SpritePainter(atlas, cells.first),
                        ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// The built-in sprites as one picture, made once (the engine's own
/// [ParticleAtlasData], small) for the sprite grids.
abstract final class ParticleSpritePictures {
  /// The picture, once made.
  static final ValueNotifier<ui.Image?> atlas = ValueNotifier(null);

  /// Pixels across a cell of [atlas].
  static const int cellSize = 64;

  static bool _making = false;

  /// Starts making [atlas], the first time asked.
  static void make() {
    if (_making || atlas.value != null) return;
    _making = true;
    final data = ParticleAtlasData.build(cellSize: cellSize, maxLevels: 1);
    ui.decodeImageFromPixels(
      data.levels.first,
      data.size,
      data.size,
      ui.PixelFormat.rgba8888,
      (image) => atlas.value = image,
    );
  }

  /// [sprite]'s cell in [atlas].
  static Rect cellOf(ParticleSprite sprite) {
    final i = sprite.index;
    const cells = ParticleAtlasData.cells;
    return Rect.fromLTWH(
      (i % cells) * cellSize.toDouble(),
      (i ~/ cells) * cellSize.toDouble(),
      cellSize.toDouble(),
      cellSize.toDouble(),
    );
  }
}

final class _SpritePainter extends CustomPainter {
  _SpritePainter(this.atlas, this.sprite);

  final ui.Image atlas;
  final ParticleSprite sprite;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(
    atlas,
    ParticleSpritePictures.cellOf(sprite),
    (Offset.zero & size).deflate(3),
    Paint()..filterQuality = FilterQuality.medium,
  );

  @override
  bool shouldRepaint(_SpritePainter old) =>
      !identical(old.atlas, atlas) || old.sprite != sprite;
}
