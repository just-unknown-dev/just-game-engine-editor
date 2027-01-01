import 'dart:math' as math;
import 'dart:typed_data' show Float32List, Int32List;

import 'package:flutter/painting.dart';
import 'package:just_game_engine/just_game_engine.dart';

import 'package:just_editor_core/host.dart';
import 'gizmo_2d_painter.dart';
import 'gizmo_3d_drag_solver.dart';

/// X, Y and Z.
const List<Color> gizmoAxisColors = [
  Color(0xFFE5484D),
  Color(0xFF30A46C),
  Color(0xFF3E8EDE),
];

const List<GizmoHandle> _moveHandles = [
  GizmoHandle.translateX,
  GizmoHandle.translateY,
  GizmoHandle.translateZ,
];
const List<GizmoHandle> _turnHandles = [
  GizmoHandle.rotateX,
  GizmoHandle.rotateY,
  GizmoHandle.rotate,
];
const List<GizmoHandle> _scaleHandles = [
  GizmoHandle.scaleX,
  GizmoHandle.scaleY,
  GizmoHandle.scaleZ,
];
const List<(int, int, GizmoHandle)> _planes = [
  (0, 1, GizmoHandle.translateXY),
  (0, 2, GizmoHandle.translateXZ),
  (1, 2, GizmoHandle.translateYZ),
];

/// Where a 3-D gizmo's handles are on screen for one entity, this frame.
///
/// The gizmo keeps a steady size on screen: its arms are [length] metres,
/// worked out from how big a metre looks where the entity is. Its axes are
/// the world's — X right, Y up (the engine's -Y), Z ahead — or the
/// entity's own ([local]). Anything behind the viewer is left out.
///
/// A handle that would be hard to use the way it is seen is left out too:
/// an arrow that points at the viewer, a square seen from its edge, the
/// far side of a ring. The squares stand on the viewer's side.
final class Gizmo3DPainter {
  Gizmo3DPainter._(
    this.view,
    this.position,
    this.origin,
    this.axes,
    this.length,
    this.tips,
    this.toViewer,
    this.size,
  );

  /// How long an arm is on the screen, in pixels, at the usual size.
  static const double armPixels = 90;

  /// The gizmo of [entity] seen through [view], or null when it has no
  /// transform or sits behind the viewer. At [pivot] when given — the
  /// middle or the base of a selection — else at the entity.
  static Gizmo3DPainter? of(
    Entity entity,
    EditorView view, {
    bool local = false,
    double? pixels,
    Vector3? pivot,
  }) {
    final transform = entity.getComponent<TransformComponent>();
    if (transform == null) return null;
    Quaternion? turn;
    if (local) {
      turn = Quaternion.identity();
      transform.rotationInto(turn);
    }
    return at(pivot ?? transform.position, view, turn: turn, pixels: pixels);
  }

  /// A gizmo at [position] seen through [view], its axes the world's or
  /// turned by [turn]; null behind the viewer. Its arms are [pixels] long
  /// on the screen, or as the Handle size setting makes them.
  static Gizmo3DPainter? at(
    Vector3 position,
    EditorView view, {
    Quaternion? turn,
    double? pixels,
  }) {
    final arm = pixels ?? armPixels * ViewportLook.gizmoScale;
    position = Vector3.copy(position);
    final origin = view.projectToScreen(position);
    if (origin == null) return null;
    final axes = [Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, 1)];
    if (turn != null) {
      for (final a in axes) {
        turn.rotate(a);
      }
    }
    // How many pixels a metre spans here: the longest of the three axes.
    var perMetre = 0.0;
    for (final a in axes) {
      final p = view.projectToScreen(position + a);
      if (p != null) perMetre = math.max(perMetre, (p - origin).distance);
    }
    final length = perMetre > 1e-6 ? arm / perMetre : 1.0;
    final tips = [
      for (final a in axes) view.projectToScreen(position + a * length),
    ];
    final toViewer = -view.screenToRay(origin).direction
      ..normalize();
    return Gizmo3DPainter._(
      view,
      position,
      origin,
      axes,
      length,
      tips,
      toViewer,
      arm / armPixels,
    );
  }

  /// The view it is seen through.
  final EditorView view;

  /// The entity's position.
  final Vector3 position;

  /// [position] on screen.
  final Offset origin;

  /// Its three axes in world space (unit length).
  final List<Vector3> axes;

  /// How long an arm is, metres.
  final double length;

  /// Where each arm ends on screen, or null behind the viewer.
  final List<Offset?> tips;

  /// The way from it to the viewer (unit length).
  final Vector3 toViewer;

  /// How big it is drawn: 1 is the usual size.
  final double size;

  /// The outer ring's radius on screen at the usual size, pixels: it turns
  /// about the way the view looks.
  static const double viewRingRadius = 104;

  /// The outer ring's radius on screen, pixels.
  double get viewRing => viewRingRadius * size;

  /// The radius of the middle handle, pixels.
  double get middle => 7 * size;

  /// The rings' radius, metres.
  double get ringRadius => length * 0.85;

  /// How plainly arm [i] is seen: 1 from the side, 0 where it points at the
  /// viewer or away, when a pixel's drag would send a thing off for miles.
  double armShown(int i) {
    final along = axes[i].dot(toViewer);
    final side = math.sqrt(math.max(0, 1 - along * along));
    return ((side - 0.13) / 0.12).clamp(0.0, 1.0);
  }

  /// How plainly the square of axes [a] and [b] is seen: 0 from its edge.
  double planeShown(int a, int b) {
    final facing = axes[3 - a - b].dot(toViewer).abs();
    return ((facing - 0.1) / 0.12).clamp(0.0, 1.0);
  }

  /// Which side of the gizmo the squares stand on along axis [i]: the
  /// viewer's.
  double _side(int i) => axes[i].dot(toViewer) < 0 ? -1 : 1;

  /// The ring turning about axis [i], as screen polylines (broken where
  /// it passes behind the viewer): the half of it that faces the viewer, or
  /// all of it when it faces them or [whole] is asked for.
  List<List<Offset>> ring(int i, {bool whole = false}) {
    final u = axes[(i + 1) % 3], v = axes[(i + 2) % 3];
    final all = whole || axes[i].dot(toViewer).abs() > 0.97;
    final radius = ringRadius;
    final du = u.dot(toViewer), dv = v.dot(toViewer);
    final out = <List<Offset>>[];
    var run = <Offset>[];
    const steps = 64;
    // Begun on the far side, so the near half is one line.
    final from = math.atan2(-dv, -du);
    for (var k = 0; k <= steps; k++) {
      final a = from + k / steps * 2 * math.pi;
      final c = math.cos(a), s = math.sin(a);
      final p = all || c * du + s * dv >= -0.02
          ? view.projectToScreen(position + u * (c * radius) + v * (s * radius))
          : null;
      if (p == null) {
        if (run.length > 1) out.add(run);
        run = <Offset>[];
      } else {
        run.add(p);
      }
    }
    if (run.length > 1) out.add(run);
    return out;
  }

  /// The small square for moving in the plane of axes [a] and [b], on
  /// screen; null when part of it is behind the viewer.
  List<Offset>? plane(int a, int b) {
    final near = length * 0.2, far = length * 0.4;
    final u = axes[a] * _side(a), v = axes[b] * _side(b);
    return _project([
      position + u * near + v * near,
      position + u * far + v * near,
      position + u * far + v * far,
      position + u * near + v * far,
    ]);
  }

  List<Offset>? _project(List<Vector3> points) {
    final out = <Offset>[];
    for (final p in points) {
      final at = view.projectToScreen(p);
      if (at == null) return null;
      out.add(at);
    }
    return out;
  }

  /// Where arm [i] starts and its head ends, clear of the middle handle.
  (Offset, Offset)? _arm(int i) {
    final ends = _project([
      position + axes[i] * (length * 0.12),
      position + axes[i] * (length * 1.17),
    ]);
    return ends == null ? null : (ends[0], ends[1]);
  }

  /// The handle under [screen] for [mode], or [GizmoHandle.none].
  GizmoHandle handleAt(Offset screen, TransformMode mode) {
    final grab = 8.0 * size;
    // Under this a handle is too faint to be meant.
    const plain = 0.3;
    final moves = mode == TransformMode.move || mode == TransformMode.all;
    final turns = mode == TransformMode.rotate || mode == TransformMode.all;
    final scales = mode == TransformMode.scale || mode == TransformMode.all;
    if ((scales || moves) && (screen - origin).distance <= grab) {
      return scales ? GizmoHandle.scaleUniform : GizmoHandle.translateView;
    }
    if (moves) {
      for (final (a, b, handle) in _planes) {
        if (planeShown(a, b) < plain) continue;
        final quad = plane(a, b);
        if (quad != null && _inQuad(screen, quad)) return handle;
      }
    }
    var best = GizmoHandle.none;
    var bestDistance = grab;
    if (moves || scales) {
      for (var i = 0; i < 3; i++) {
        if (armShown(i) < plain) continue;
        final arm = _arm(i);
        if (arm == null) continue;
        final d = _toSegment(screen, arm.$1, arm.$2);
        if (d < bestDistance) {
          bestDistance = d;
          best = moves ? _moveHandles[i] : _scaleHandles[i];
        }
      }
    }
    if (best != GizmoHandle.none) return best;
    if (turns && ((screen - origin).distance - viewRing).abs() <= grab) {
      return GizmoHandle.rotateView;
    }
    if (turns) {
      for (var i = 0; i < 3; i++) {
        for (final run in ring(i)) {
          for (var k = 1; k < run.length; k++) {
            final d = _toSegment(screen, run[k - 1], run[k]);
            if (d < bestDistance) {
              bestDistance = d;
              best = _turnHandles[i];
            }
          }
        }
      }
    }
    return best;
  }

  static double _toSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final length2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (length2 < 1e-9) return (p - a).distance;
    final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / length2).clamp(
      0.0,
      1.0,
    );
    return (p - (a + ab * t)).distance;
  }

  static bool _inQuad(Offset p, List<Offset> q) {
    // Same side of every edge (either winding).
    var sign = 0;
    for (var i = 0; i < 4; i++) {
      final a = q[i], b = q[(i + 1) % 4];
      final cross =
          (b.dx - a.dx) * (p.dy - a.dy) - (b.dy - a.dy) * (p.dx - a.dx);
      final s = cross > 0 ? 1 : (cross < 0 ? -1 : 0);
      if (s == 0) continue;
      if (sign == 0) {
        sign = s;
      } else if (s != sign) {
        return false;
      }
    }
    return true;
  }
}

/// The colour of a handle under the pointer or being dragged.
const Color gizmoHighlight = Color(0xFFFFD43B);

const Color _plainHandle = Color(0xFFF1F1F1);

/// Draws [gizmo] for [mode]: arrows and plane squares to move, rings to
/// turn, boxes to scale; [active] (being dragged or under the pointer) in
/// yellow. While a [drag] lasts, only the handle it goes by, with what the
/// drag has done: the line it moves along, the angle it has turned.
void paintGizmo3D(
  Canvas canvas,
  Gizmo3DPainter gizmo, {
  required TransformMode mode,
  GizmoHandle active = GizmoHandle.none,
  GizmoDragMeasure? drag,
}) {
  final brush = _GizmoBrush(canvas, gizmo);
  if (drag != null) {
    brush.dragging(active, drag);
    return;
  }
  final moves = mode == TransformMode.move || mode == TransformMode.all;
  final turns = mode == TransformMode.rotate || mode == TransformMode.all;
  final scales = mode == TransformMode.scale || mode == TransformMode.all;
  if (turns) {
    // The outer ring: a turn about the way the view looks.
    brush.viewRing(on: active == GizmoHandle.rotateView);
    for (var i = 0; i < 3; i++) {
      brush.ring(i, on: active == _turnHandles[i]);
    }
  }
  if (moves) {
    for (final (a, b, handle) in _planes) {
      brush.plane(a, b, on: active == handle);
    }
  }
  if (moves || scales) {
    // Those pointing away first: the near ones lie over them.
    final order = [0, 1, 2]
      ..sort(
        (a, b) => gizmo.axes[a]
            .dot(gizmo.toViewer)
            .compareTo(gizmo.axes[b].dot(gizmo.toViewer)),
      );
    for (final i in order) {
      brush.arm(
        i,
        arrow: moves,
        on: active == (moves ? _moveHandles[i] : _scaleHandles[i]),
      );
    }
  }
  if (scales) {
    brush.cube(
      gizmo.position,
      gizmo.length * 0.06,
      active == GizmoHandle.scaleUniform ? gizmoHighlight : _plainHandle,
      1,
    );
  } else if (moves) {
    brush.middle(on: active == GizmoHandle.translateView);
  } else {
    canvas.drawCircle(gizmo.origin, 3, Paint()..color = _plainHandle);
  }
}

/// Draws a gizmo's parts, each line with a dark one under it so that it is
/// seen on a bright wall.
final class _GizmoBrush {
  _GizmoBrush(this.canvas, this.gizmo);

  final Canvas canvas;
  final Gizmo3DPainter gizmo;

  static Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..strokeWidth = width
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;

  static Color _under(double shown) =>
      const Color(0xFF000000).withValues(alpha: 0.4 * shown);

  void _line(Path path, Color color, double width, [double shown = 1]) {
    canvas
      ..drawPath(path, _stroke(_under(shown), width + 2))
      ..drawPath(
        path,
        _stroke(color.withValues(alpha: color.a * shown), width),
      );
  }

  static Path _lineOf(Offset a, Offset b) => Path()
    ..moveTo(a.dx, a.dy)
    ..lineTo(b.dx, b.dy);

  void viewRing({required bool on}) => _line(
    Path()
      ..addOval(Rect.fromCircle(center: gizmo.origin, radius: gizmo.viewRing)),
    on ? gizmoHighlight : _plainHandle.withValues(alpha: 0.65),
    on ? 3 : 1.5,
  );

  void ring(int i, {required bool on, bool whole = false}) {
    final path = Path();
    for (final run in gizmo.ring(i, whole: whole)) {
      path.addPolygon(run, false);
    }
    _line(path, on ? gizmoHighlight : gizmoAxisColors[i], on ? 3 : 2);
  }

  void plane(int a, int b, {required bool on}) {
    final shown = gizmo.planeShown(a, b);
    if (shown <= 0) return;
    final quad = gizmo.plane(a, b);
    if (quad == null) return;
    final color = on ? gizmoHighlight : gizmoAxisColors[3 - a - b];
    final path = Path()..addPolygon(quad, true);
    canvas
      ..drawPath(
        path,
        Paint()..color = color.withValues(alpha: (on ? 0.6 : 0.38) * shown),
      )
      ..drawPath(path, _stroke(color.withValues(alpha: shown), on ? 2 : 1.2));
  }

  /// The arm along axis [i], an arrow's or a box's; [reach] times its
  /// length.
  void arm(int i, {required bool arrow, required bool on, double reach = 1}) {
    // One in use is seen however it lies.
    final shown = on ? 1.0 : gizmo.armShown(i);
    if (shown <= 0) return;
    final color = on ? gizmoHighlight : gizmoAxisColors[i];
    final axis = gizmo.axes[i], length = gizmo.length;
    final end = gizmo.position + axis * (length * reach);
    final line = gizmo._project([
      gizmo.position + axis * (length * 0.12 * reach.sign),
      end,
    ]);
    if (line == null) return;
    _line(
      _lineOf(line[0], line[1]),
      color,
      (on ? 3.5 : 2.5) * gizmo.size,
      shown,
    );
    if (arrow) {
      _cone(i, end, color, shown);
    } else {
      cube(end, length * 0.05, color, shown);
    }
  }

  /// An arrowhead: a cone on axis [i] from [base], its foot darker where it
  /// is seen from behind.
  void _cone(int i, Vector3 base, Color color, double shown) {
    final u = gizmo.axes[(i + 1) % 3], v = gizmo.axes[(i + 2) % 3];
    final radius = gizmo.length * 0.055;
    const steps = 14;
    final foot = gizmo._project([
      for (var k = 0; k < steps; k++)
        base +
            u * (math.cos(k / steps * 2 * math.pi) * radius) +
            v * (math.sin(k / steps * 2 * math.pi) * radius),
    ]);
    final tip = gizmo.view.projectToScreen(
      base + gizmo.axes[i] * (gizmo.length * 0.17),
    );
    if (foot == null || tip == null) return;
    final whole = Path()..addPolygon(_hull([...foot, tip]), true);
    canvas
      ..drawPath(whole, _stroke(_under(shown), 2))
      ..drawPath(whole, Paint()..color = color.withValues(alpha: shown));
    if (gizmo.axes[i].dot(gizmo.toViewer) < 0) {
      canvas.drawPath(
        Path()..addPolygon(foot, true),
        Paint()
          ..color = Color.lerp(
            color,
            const Color(0xFF000000),
            0.35,
          )!.withValues(alpha: shown),
      );
    }
  }

  /// A box of [half] metres a side about [centre], along the gizmo's axes:
  /// the sides that face the viewer, each as light as it faces them.
  void cube(Vector3 centre, double half, Color color, double shown) {
    final axes = gizmo.axes;
    for (var k = 0; k < 3; k++) {
      final facing = axes[k].dot(gizmo.toViewer);
      final out = axes[k] * (facing < 0 ? -half : half);
      final u = axes[(k + 1) % 3] * half, v = axes[(k + 2) % 3] * half;
      final face = gizmo._project([
        centre + out + u + v,
        centre + out - u + v,
        centre + out - u - v,
        centre + out + u - v,
      ]);
      if (face == null) return;
      final path = Path()..addPolygon(face, true);
      canvas
        ..drawPath(path, _stroke(_under(shown), 1))
        ..drawPath(
          path,
          Paint()
            ..color = Color.lerp(
              const Color(0xFF000000),
              color,
              0.6 + 0.4 * facing.abs(),
            )!.withValues(alpha: shown),
        );
    }
  }

  /// The middle handle, which moves across the view.
  void middle({required bool on}) {
    final color = on ? gizmoHighlight : _plainHandle;
    final path = Path()
      ..addOval(Rect.fromCircle(center: gizmo.origin, radius: gizmo.middle));
    canvas.drawPath(
      path,
      Paint()..color = color.withValues(alpha: on ? 0.7 : 0.3),
    );
    _line(path, color, 1.6);
  }

  // ── While dragging ───────────────────────────────────────────────────────

  void dragging(GizmoHandle handle, GizmoDragMeasure drag) {
    switch (handle.op) {
      case GizmoOp.translate:
        _moving(handle, drag);
      case GizmoOp.rotate:
        _turning(handle, drag);
      case GizmoOp.scale:
        final uniform = handle == GizmoHandle.scaleUniform;
        for (var i = 0; i < 3; i++) {
          if (!uniform && !handle.uses(1 << i)) continue;
          arm(
            i,
            arrow: false,
            on: !uniform,
            reach: drag.factor.clamp(-2.5, 2.5),
          );
        }
        cube(
          gizmo.position,
          gizmo.length * 0.06,
          uniform ? gizmoHighlight : _plainHandle,
          1,
        );
      case GizmoOp.none:
        break;
    }
  }

  /// The lines a move goes along, right across the level, and how far it
  /// has come from where it began.
  void _moving(GizmoHandle handle, GizmoDragMeasure drag) {
    final free = handle == GizmoHandle.translateView;
    final along = [
      if (!free)
        for (var i = 0; i < 3; i++)
          if (handle.uses(1 << i)) i,
    ];
    for (final i in along) {
      canvas.drawPath(
        _across(gizmo.position, drag.axes[i]),
        _stroke(gizmoAxisColors[i].withValues(alpha: 0.7), 1.2),
      );
    }
    final from = gizmo.view.projectToScreen(drag.from);
    if (from != null && (from - gizmo.origin).distance > 2) {
      _line(_lineOf(from, gizmo.origin), _plainHandle, 1.2);
      canvas
        ..drawCircle(from, 4, Paint()..color = _under(1))
        ..drawCircle(from, 3, Paint()..color = _plainHandle);
    }
    if (along.length == 1) {
      arm(along.single, arrow: true, on: true);
    } else if (along.length == 2) {
      plane(along[0], along[1], on: true);
    }
    middle(on: free);
  }

  /// The whole ring, the angle turned as a wedge of it, and a tick at every
  /// step while the turn snaps.
  void _turning(GizmoHandle handle, GizmoDragMeasure drag) {
    final about = _turnHandles.indexOf(handle);
    if (about < 0) {
      viewRing(on: true);
    } else {
      ring(about, on: true, whole: true);
    }
    final axis = drag.turnAxis, from = drag.turnFrom;
    if (axis == null || from == null) return;
    final radius = about < 0
        ? gizmo.length *
              gizmo.viewRing /
              (Gizmo3DPainter.armPixels * gizmo.size)
        : gizmo.ringRadius;
    Offset? at(double angle, double r) {
      final way = Vector3.copy(from);
      Quaternion.axisAngle(axis, angle).rotate(way);
      return gizmo.view.projectToScreen(gizmo.position + way * r);
    }

    final step = drag.step;
    if (step > 0 && 2 * math.pi / step <= 72) {
      final ticks = Path();
      for (var k = 0; k * step < 2 * math.pi - 1e-6; k++) {
        final a = at(k * step, radius), b = at(k * step, radius * 1.07);
        if (a == null || b == null) continue;
        ticks
          ..moveTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy);
      }
      canvas.drawPath(ticks, _stroke(_plainHandle.withValues(alpha: 0.8), 1.4));
    }
    final steps = math.max(2, (drag.angle.abs() / (math.pi / 32)).ceil());
    final edge = [
      for (var k = 0; k <= steps; k++) ?at(drag.angle * k / steps, radius),
    ];
    if (edge.length < 2) return;
    canvas.drawPath(
      Path()..addPolygon([gizmo.origin, ...edge], true),
      Paint()..color = gizmoHighlight.withValues(alpha: 0.25),
    );
    _line(
      Path()..addPolygon([edge.first, gizmo.origin, edge.last], false),
      gizmoHighlight,
      1.4,
    );
  }

  /// The line through [point] in [direction] as far as it is seen.
  Path _across(Vector3 point, Vector3 direction) {
    final path = Path();
    for (final way in const [1.0, -1.0]) {
      var last = gizmo.view.projectToScreen(point);
      for (var t = gizmo.length / 2; t < gizmo.length * 20000; t *= 2) {
        final at = gizmo.view.projectToScreen(point + direction * (t * way));
        if (at == null || at.distanceSquared > 1e10) break;
        if (last != null) {
          path
            ..moveTo(last.dx, last.dy)
            ..lineTo(at.dx, at.dy);
        }
        last = at;
      }
    }
    return path;
  }

  /// The corners of [points] a string round them would touch, in order.
  static List<Offset> _hull(List<Offset> points) {
    final sorted = [...points]
      ..sort(
        (a, b) => a.dx != b.dx ? a.dx.compareTo(b.dx) : a.dy.compareTo(b.dy),
      );
    List<Offset> half(Iterable<Offset> from) {
      final out = <Offset>[];
      for (final p in from) {
        while (out.length > 1) {
          final a = out[out.length - 2], b = out.last;
          final turn =
              (b.dx - a.dx) * (p.dy - a.dy) - (b.dy - a.dy) * (p.dx - a.dx);
          if (turn > 0) break;
          out.removeLast();
        }
        out.add(p);
      }
      return out..removeLast();
    }

    return [...half(sorted), ...half(sorted.reversed)];
  }
}

/// Hit-tests in 3-D: the selected entity's [Gizmo3DPainter] handles first, then
/// the entity under the pointer by [picker] ([RayEntityPicker]).
class Gizmo3DHitTester extends Gizmo2DHitTester {
  /// A hit tester picking with [picker] of what [where] passes, with the
  /// gizmo in the entity's own axes while [local] says so.
  Gizmo3DHitTester({
    EntityRayTestList? tests,
    bool Function(Entity entity)? where,
    bool Function()? local,
    this.pivot,
  }) : picker = RayEntityPicker(tests: tests, where: where),
       _local = local;

  /// Where the gizmo sits on the selection; the selected entity when null.
  final Vector3? Function()? pivot;

  /// What finds an entity under the pointer.
  final RayEntityPicker picker;

  final bool Function()? _local;

  @override
  GizmoHitResult hitTest(
    Offset screenPos,
    Entity? selected,
    List<Entity> entities,
    EditorView camera,
    Size canvasSize, {
    TransformMode mode = TransformMode.all,
    Set<TransformMode>? allows,
  }) {
    if (selected != null) {
      final gizmo = Gizmo3DPainter.of(
        selected,
        camera,
        local: _local?.call() ?? false,
        pivot: pivot?.call(),
      );
      final handle = gizmo?.handleAt(screenPos, mode) ?? GizmoHandle.none;
      if (handle != GizmoHandle.none) return GizmoHitResult(handle, selected);
    }
    final entity = picker.pickAt(camera, screenPos, entities);
    return entity == null
        ? const GizmoHitResult(GizmoHandle.none, null)
        : GizmoHitResult(GizmoHandle.body, entity);
  }
}

/// Where the ray tests a picker uses come from (the scope's, which modules
/// add to).
typedef EntityRayTestList = List<EntityRayTest> Function();

/// The rectangle [entity]'s 3-D bounds cover on screen, or null when any
/// corner is behind the viewer.
Rect? screenBoundsOf3D(Entity entity, EditorView view) {
  final box = Aabb3();
  if (!RayEntityPicker.boundsOf(entity, box)) return null;
  double? left, top, right, bottom;
  for (var i = 0; i < 8; i++) {
    final p = view.projectToScreen(
      Vector3(
        i & 1 == 0 ? box.min.x : box.max.x,
        i & 2 == 0 ? box.min.y : box.max.y,
        i & 4 == 0 ? box.min.z : box.max.z,
      ),
    );
    if (p == null) return null;
    left = math.min(left ?? p.dx, p.dx);
    top = math.min(top ?? p.dy, p.dy);
    right = math.max(right ?? p.dx, p.dx);
    bottom = math.max(bottom ?? p.dy, p.dy);
  }
  return Rect.fromLTRB(left!, top!, right!, bottom!);
}

/// The spacing a grid seen through [view] is drawn at near [at]: [step]
/// metres when its lines stay at least [minPixels] apart on screen there,
/// else the first of a metre, ten, a hundred… that does.
double gridSpacing(
  EditorView view,
  Vector3 at,
  double step, {
  double minPixels = 8,
}) {
  final base = step > 0 ? step : 1.0;
  final eye = view.projectToScreen(at);
  final aside =
      view.projectToScreen(Vector3(at.x + 1, at.y, at.z)) ??
      view.projectToScreen(Vector3(at.x, at.y, at.z + 1));
  if (eye == null || aside == null) return base;
  final perMetre = (aside - eye).distance;
  if (perMetre <= 0) return base;
  if (base * perMetre >= minPixels) return base;
  var spacing = base < 1 ? 1.0 : base * 10;
  while (spacing * perMetre < minPixels && spacing < 1e5) {
    spacing *= 10;
  }
  return spacing;
}

/// A grid on [plane] — the ground at y = 0 unless the 3-D designer moved
/// or turned it — around where [view] looks: a line every [spacing]
/// metres (see [gridSpacing]) for 50 lines each way, every metre or every
/// tenth line brighter, the axes in their colours. Lines passing behind the viewer are drawn
/// only where they are in front.
void paintPlaneGrid(
  Canvas canvas,
  EditorView view, {
  WorkingPlane plane = WorkingPlane.ground,
  double step = 1,
}) {
  // The plane's two directions, as world axes: (u, v).
  final (u, v) = switch (plane.axis) {
    WorkingPlaneAxis.ground => (0, 2),
    WorkingPlaneAxis.front => (0, 1),
    WorkingPlaneAxis.side => (2, 1),
  };
  Vector3 point(double a, double b) {
    final c = [0.0, 0.0, 0.0];
    c[plane.axis.axis] = plane.offset;
    c[u] = a;
    c[v] = b;
    return Vector3(c[0], c[1], c[2]);
  }

  final focus = view.focus;
  final f = [focus.x, focus.y, focus.z];
  final centre = point(f[u], f[v]);
  final spacing = gridSpacing(view, centre, step);
  const cells = 50;
  // Centred on a major line, so the bright lines stay put as the view
  // moves.
  final block = spacing < 1 ? 1.0 : spacing * 10;
  final cu = (f[u] / block).roundToDouble() * block;
  final cv = (f[v] / block).roundToDouble() * block;
  const faint = Color(0x22FFFFFF), bright = Color(0x44FFFFFF);
  // A line of constant u runs along v, and is the v axis where u is 0.
  final alongV = gizmoAxisColors[v].withValues(alpha: 0.8);
  final alongU = gizmoAxisColors[u].withValues(alpha: 0.8);
  // Two thousand pieces a frame, drawn together: put on the screen with the
  // view's camera read once, not looked up for each.
  final projector = ScreenProjector(view);
  const pieces = 10, most = (cells * 2 + 1) * 2 * pieces;
  final lines = Float32List(most * 4), colors = Int32List(most * 2);
  final half = cells * spacing;
  var n = 0;
  final at = Float32List(4);
  // How strong the grid is at (a, b) of its plane: it fades out towards its
  // edge, where lines crowd on the horizon and it would end in a cut.
  double strength(double a, double b) {
    final far =
        math.sqrt((a - f[u]) * (a - f[u]) + (b - f[v]) * (b - f[v])) / half;
    final t = ((1 - far) / 0.6).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  void line(double a0, double b0, double a1, double b1, Color color) {
    // In pieces, so a line reaching behind the viewer keeps its front part.
    final alpha = color.a * 255, rgb = color.toARGB32() & 0xFFFFFF;
    var hasLast = false;
    var last = 0;
    final p = [0.0, 0.0, 0.0]..[plane.axis.axis] = plane.offset;
    for (var k = 0; k <= pieces; k++) {
      final a = a0 + (a1 - a0) * k / pieces, b = b0 + (b1 - b0) * k / pieces;
      p[u] = a;
      p[v] = b;
      final seen = projector.put(p[0], p[1], p[2], at, 2);
      final tint = ((alpha * strength(a, b)).round() << 24) | rgb;
      if (seen && hasLast && (tint | last) >>> 24 != 0) {
        lines.setAll(n * 4, at);
        colors
          ..[n * 2] = last
          ..[n * 2 + 1] = tint;
        n++;
      }
      if (seen) {
        at[0] = at[2];
        at[1] = at[3];
      }
      hasLast = seen;
      last = tint;
    }
  }

  // Lines under a metre apart are brighter every metre; others every ten.
  final majorEvery = spacing < 1 ? math.max(1, (1 / spacing).round()) : 10;
  // The axes last, over the other lines.
  for (final axes in const [false, true]) {
    for (var i = -cells; i <= cells; i++) {
      final a = cu + i * spacing, b = cv + i * spacing;
      final other = (i % majorEvery) == 0 ? bright : faint;
      final onV = a.abs() < spacing / 2, onU = b.abs() < spacing / 2;
      if (onV == axes) {
        line(a, cv - half, a, cv + half, onV ? alongV : other);
      }
      if (onU == axes) {
        line(cu - half, b, cu + half, b, onU ? alongU : other);
      }
    }
  }
  ScreenLines.draw(canvas, lines, n, Paint()..strokeWidth = 1, colors: colors);
}
