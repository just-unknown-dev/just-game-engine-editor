import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color, Paint, PaintingStyle;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

import 'package:just_editor_core/host.dart';
import 'hull_outline.dart';

/// The shapes of the 3-D colliders and characters in a 3-D scene, as wire
/// outlines: faint for all of them, bright for the selection; sensors in
/// yellow, characters in blue. A collider matching its entity's shape shows
/// the parts it is made of.
final class Collider3DOverlay extends ViewportOverlay {
  /// How many outlines are kept, each kind: more than a scene has distinct
  /// shapes, so drawing every frame finds them all made.
  static const int cacheSize = 512;

  /// The smallest part of a shape drawn, in pixels from its middle, and the
  /// smallest drawn with its curves in full. A city's far trees and
  /// bollards are specks of a few lines each, thousands of them. What is
  /// selected is drawn at any size.
  static const double smallest = 4, smallestInFull = 40;

  // The outlines of matched shapes, by their key, and of the plain shapes,
  // by shape and size: worked out once each, the least recently drawn
  // let go first.
  final Map<Object, _Outline> _matched = {};
  final Map<Object, _Outline> _plain = {};

  // Collision shapes in space.
  @override
  GizmoKind get gizmoKind => GizmoKind.colliders;

  @override
  String get id => 'physics3d.colliders';

  @override
  String get label => 'Colliders';

  @override
  Dimensions get dimensions => Dimensions.threeD;

  // The frame's lines, by how they are drawn ([_paints]): gathered here
  // and drawn a batch a call. Thousands of them in a level with terrain
  // and meshes; a call a line, each point put on the screen through the
  // view on its own, cost more than the rest of the frame.
  final List<_Lines> _batches = [for (var i = 0; i < 6; i++) _Lines()];
  final Matrix4 _matrix = Matrix4.identity();
  final Float64List _place = Float64List(12);

  /// How each batch is drawn: colliders, sensors and characters, each
  /// faint and then selected — drawn in that order, so a selection's
  /// lines lie over the rest.
  static final List<Paint> _paints = [
    _paint(const Color(0xFF7CFC9A), false),
    _paint(const Color(0xFFFFD54F), false),
    _paint(const Color(0xFF64B5F6), false),
    _paint(const Color(0xFF7CFC9A), true),
    _paint(const Color(0xFFFFD54F), true),
    _paint(const Color(0xFF64B5F6), true),
  ];

  @override
  void paint(ViewportOverlayContext context) {
    _gather(context);
    for (var i = 0; i < _batches.length; i++) {
      context.drawLines(_batches[i].points, _batches[i].count, _paints[i]);
    }
  }

  /// Whether every collider in view is outlined, as the Collision view does,
  /// or only the selection's: a city's all at once hide the city.
  bool all = false;

  /// The lines [paint] draws, in the world.
  @visibleForTesting
  List<(Vector3, Vector3)> linesOf(ViewportOverlayContext context) {
    _gather(context);
    return [
      for (final batch in _batches)
        for (var i = 0; i < batch.count; i++)
          (batch.point(i * 6), batch.point(i * 6 + 3)),
    ];
  }

  /// Fills [_batches] with what there is to draw.
  void _gather(ViewportOverlayContext context) {
    final world = context.world;
    for (final batch in _batches) {
      batch.count = 0;
    }
    final some = all ? null : _ofSelection(context);
    for (final entity
        in some ?? world.query([TransformComponent, Collider3DComponent])) {
      if (!entity.hasComponent<Collider3DComponent>()) continue;
      final c = entity.getComponent<Collider3DComponent>()!;
      final outline = c.shape == Collider3DShape.matchShape
          ? _matchedOutline(
              entity.components.whereType<SolidShapeSource>().firstOrNull,
            )
          : _plainOutline(c);
      if (outline == null) continue;
      entity.getComponent<TransformComponent>()!.localToWorldInto(_matrix);
      _placeCollider(c);
      final sensor =
          entity.getComponent<RigidBody3DComponent>()?.isSensor ?? false;
      _add(context, entity, outline, sensor ? 1 : 0);
    }
    for (final entity
        in some ??
            world.query([TransformComponent, CharacterBody3DComponent])) {
      if (!entity.hasComponent<CharacterBody3DComponent>()) continue;
      final ch = entity.getComponent<CharacterBody3DComponent>()!;
      // Its feet are its position; the capsule stands up from them (-Y).
      final feet = entity.getComponent<TransformComponent>()!.position;
      final outline = _cached(_plain, (
        'character',
        ch.radius,
        ch.height,
      ), () => [_Part.capsule(ch.radius, ch.height)]);
      _place
        ..fillRange(0, 9, 0)
        ..[0] = 1
        ..[4] = 1
        ..[8] = 1
        ..[9] = feet.x
        ..[10] = feet.y - ch.height / 2
        ..[11] = feet.z;
      _add(context, entity, outline, 2);
    }
  }

  /// What is selected and all that is part of it, of what has a place: a
  /// car's wheels and doors with the car.
  static List<Entity> _ofSelection(ViewportOverlayContext context) {
    final world = context.world;
    final seen = <EntityId>{};
    final out = <Entity>[];
    void add(Entity entity) {
      if (!seen.add(entity.id)) return;
      if (entity.hasComponent<TransformComponent>()) out.add(entity);
      for (final id
          in entity.getComponent<ChildrenComponent>()?.childIds ??
              const <EntityId>[]) {
        final child = world.getEntity(id);
        if (child != null) add(child);
      }
    }

    context.scope.sceneState.selectedEntities.forEach(add);
    return out;
  }

  /// Adds [outline], placed by [_place], to the batch of its [kind]: what of
  /// it is on the screen and large enough to make out. Whether [entity] may
  /// be drawn is asked after that, since most of a big level is neither.
  void _add(
    ViewportOverlayContext context,
    Entity entity,
    _Outline outline,
    int kind,
  ) {
    final m = _place;
    final scale = _stretch(m);
    double seen(double x, double y, double z, double radius) =>
        context.projector.sizeOnScreen(
          m[0] * x + m[3] * y + m[6] * z + m[9],
          m[1] * x + m[4] * y + m[7] * z + m[10],
          m[2] * x + m[5] * y + m[8] * z + m[11],
          radius * scale,
          context.size,
        );

    final whole = seen(outline.x, outline.y, outline.z, outline.radius);
    if (whole <= 0) return;
    final selected = context.isSelected(entity);
    if (whole < smallest && !selected || !context.isShown(entity)) return;
    final batch = _batches[kind + (selected ? 3 : 0)];
    final parts = outline.parts;
    if (parts.length == 1) {
      batch.add(parts.single, m, full: whole >= smallestInFull);
      return;
    }
    // A wood is one shape of hundreds of trunks: each by itself.
    for (final part in parts) {
      final size = seen(part.x, part.y, part.z, part.radius);
      if (size <= 0 || size < smallest && !selected) continue;
      batch.add(part, m, full: size >= smallestInFull);
    }
  }

  /// The most [m]'s columns make anything longer: the longest of them, or
  /// all three together when they are askew (turned in a parent stretched
  /// one way), where a slanting line grows by more than any one.
  static double _stretch(Float64List m) {
    double dot(int i, int k) =>
        m[i] * m[k] + m[i + 1] * m[k + 1] + m[i + 2] * m[k + 2];
    final x = dot(0, 0), y = dot(3, 3), z = dot(6, 6), all = x + y + z;
    final askew =
        dot(0, 3).abs() + dot(3, 6).abs() + dot(6, 0).abs() > 1e-6 * all;
    return math.sqrt(askew ? all : math.max(x, math.max(y, z)));
  }

  /// Sets [_place] to take a point of [c]'s outline into the world: scaled,
  /// turned and moved as [c] says, then as its entity ([_matrix]) is. Three
  /// columns and the place they start from.
  void _placeCollider(Collider3DComponent c) {
    final e = _matrix.storage, m = _place;
    final turn = Quaternion.euler(c.rotation.x, c.rotation.y, c.rotation.z);
    void column(int at, Vector3 v) {
      m[at] = e[0] * v.x + e[4] * v.y + e[8] * v.z;
      m[at + 1] = e[1] * v.x + e[5] * v.y + e[9] * v.z;
      m[at + 2] = e[2] * v.x + e[6] * v.y + e[10] * v.z;
    }

    final axis = Vector3(c.scale.x, 0, 0);
    turn.rotate(axis);
    column(0, axis);
    axis.setValues(0, c.scale.y, 0);
    turn.rotate(axis);
    column(3, axis);
    axis.setValues(0, 0, c.scale.z);
    turn.rotate(axis);
    column(6, axis);
    column(9, c.offset);
    m[9] += e[12];
    m[10] += e[13];
    m[11] += e[14];
  }

  _Outline? _matchedOutline(SolidShapeSource? source) => source == null
      ? null
      : _cached(
          _matched,
          source.solidKey,
          () => [for (final part in source.solidParts) _Part.of(part)],
        );

  /// [c]'s outline, made once for its shape and size.
  _Outline _plainOutline(Collider3DComponent c) => _cached(_plain, (
    c.shape,
    c.size.x,
    c.size.y,
    c.size.z,
    c.radius,
    c.height,
  ), () => [_Part.plain(c)]);

  /// [key]'s outline in [cache], of the parts [make] gives when missing; the
  /// cache keeps the [cacheSize] drawn most recently.
  static _Outline _cached(
    Map<Object, _Outline> cache,
    Object key,
    List<_Part> Function() make,
  ) {
    final known = cache.remove(key);
    if (known != null) return cache[key] = known;
    if (cache.length >= cacheSize) cache.remove(cache.keys.first);
    return cache[key] = _Outline(make());
  }

  /// One convex part of a matched shape as line segments in its entity's
  /// own space.
  static List<(Vector3, Vector3)> partLines(SolidPart part) =>
      _Part.of(part).lines();

  static Paint _paint(Color color, bool selected) => Paint()
    ..color = color.withValues(alpha: selected ? 0.95 : 0.35)
    ..strokeWidth = selected ? 1.5 : 1
    ..style = PaintingStyle.stroke;

  /// [c]'s outline as line segments in its own space (before its offset,
  /// rotation and scale). A mesh, hull or height field shows the box its
  /// model or heights fill — here a metre cube, until the shape is built.
  static List<(Vector3, Vector3)> shapeLines(Collider3DComponent c) =>
      _Part.plain(c).lines();

  /// The twelve edges of a box of [half] extents about the origin.
  static List<(Vector3, Vector3)> boxLines(Vector3 half) =>
      _Part.box(half.x, half.y, half.z).lines();

  /// A capsule [height] tall overall, about the origin, standing along Y.
  static List<(Vector3, Vector3)> capsuleLines(double radius, double height) =>
      _Part.capsule(radius, height).lines();
}

/// A shape's outline in its own space: its parts, and the ball round them.
final class _Outline {
  _Outline(this.parts) {
    if (parts.isEmpty) return;
    const far = double.infinity;
    final lo = Vector3(far, far, far), hi = -lo;
    for (final p in parts) {
      final r = p.radius;
      lo.setValues(
        math.min(lo.x, p.x - r),
        math.min(lo.y, p.y - r),
        math.min(lo.z, p.z - r),
      );
      hi.setValues(
        math.max(hi.x, p.x + r),
        math.max(hi.y, p.y + r),
        math.max(hi.z, p.z + r),
      );
    }
    x = (lo.x + hi.x) / 2;
    y = (lo.y + hi.y) / 2;
    z = (lo.z + hi.z) / 2;
    radius = parts.length == 1
        ? parts.single.radius
        : [
            for (final p in parts)
              math.sqrt(
                    (p.x - x) * (p.x - x) +
                        (p.y - y) * (p.y - y) +
                        (p.z - z) * (p.z - z),
                  ) +
                  p.radius,
          ].reduce(math.max);
  }

  final List<_Part> parts;

  /// The ball's middle and radius; a radius below 0 for no parts at all.
  double x = 0, y = 0, z = 0, radius = -1;
}

/// One part of a shape as a [_Wire] every part of its kind shares and what
/// makes it this one: where its middle is, how far it reaches along each
/// axis, and how far its two ends stand apart. A wood's thousands of trunks
/// are a few numbers each, where each had kept its own hundred lines.
final class _Part {
  _Part(
    this.wire, {
    this.coarse,
    this.x = 0,
    this.y = 0,
    this.z = 0,
    this.ax = 1,
    this.ay = 1,
    this.az = 1,
    this.half = 0,
    required this.radius,
  });

  /// A box of these half extents about ([x], [y], [z]).
  _Part.box(
    double halfX,
    double halfY,
    double halfZ, [
    double x = 0,
    double y = 0,
    double z = 0,
  ]) : this(
         _Wire.box,
         x: x,
         y: y,
         z: z,
         ax: halfX,
         ay: halfY,
         az: halfZ,
         radius: math.sqrt(halfX * halfX + halfY * halfY + halfZ * halfZ),
       );

  _Part.sphere(double radius, [double x = 0, double y = 0, double z = 0])
    : this(
        _Wire.sphere,
        coarse: _Wire.coarseSphere,
        x: x,
        y: y,
        z: z,
        ax: radius,
        ay: radius,
        az: radius,
        radius: radius,
      );

  /// A capsule [height] tall overall, standing along Y.
  _Part.capsule(
    double radius,
    double height, [
    double x = 0,
    double y = 0,
    double z = 0,
  ]) : this(
         _Wire.capsule,
         coarse: _Wire.coarseCapsule,
         x: x,
         y: y,
         z: z,
         ax: radius,
         ay: radius,
         az: radius,
         half: math.max(0, height / 2 - radius),
         radius: math.max(radius, height / 2),
       );

  /// A cylinder of [half] its height, standing along Y.
  _Part.cylinder(
    double radius,
    double half, [
    double x = 0,
    double y = 0,
    double z = 0,
  ]) : this(
         _Wire.cylinder,
         coarse: _Wire.coarseCylinder,
         x: x,
         y: y,
         z: z,
         ax: radius,
         ay: radius,
         az: radius,
         half: half,
         radius: math.sqrt(radius * radius + half * half),
       );

  /// Lines of its own, in the shape's space.
  factory _Part.own(List<(Vector3, Vector3)> lines) {
    if (lines.isEmpty) return _Part(Float32List(0), radius: -1);
    final lo = Vector3.copy(lines.first.$1), hi = Vector3.copy(lines.first.$1);
    for (final (a, b) in lines) {
      for (final p in [a, b]) {
        lo.setValues(
          math.min(lo.x, p.x),
          math.min(lo.y, p.y),
          math.min(lo.z, p.z),
        );
        hi.setValues(
          math.max(hi.x, p.x),
          math.max(hi.y, p.y),
          math.max(hi.z, p.z),
        );
      }
    }
    final middle = (lo + hi)..scale(0.5);
    return _Part(
      _Wire.of([for (final (a, b) in lines) (a - middle, 0, b - middle, 0)]),
      x: middle.x,
      y: middle.y,
      z: middle.z,
      radius: lo.distanceTo(hi) / 2,
    );
  }

  factory _Part.of(SolidPart part) => switch (part) {
    SolidBox p => _Part.box(p.halfX, p.halfY, p.halfZ, p.x, p.y, p.z),
    SolidSphere p => _Part.sphere(p.radius, p.x, p.y, p.z),
    SolidCapsule p => _Part.capsule(
      p.radius,
      (p.halfHeight + p.radius) * 2,
      p.x,
      p.y,
      p.z,
    ),
    SolidCylinder p => _Part.cylinder(p.radius, p.halfHeight, p.x, p.y, p.z),
    SolidHull p => _Part.own(HullOutline.of(p.points)),
    SolidMesh p => _Part.own(_Wire.mesh(p.positions, p.indices)),
    SolidHeightField p => _Part.own(
      _Wire.field(p.heights, p.sampleCount, p.cellSize, Vector3(p.x, p.y, p.z)),
    ),
  };

  factory _Part.plain(Collider3DComponent c) => switch (c.shape) {
    Collider3DShape.box => _Part.box(c.size.x / 2, c.size.y / 2, c.size.z / 2),
    Collider3DShape.sphere => _Part.sphere(c.radius),
    Collider3DShape.capsule => _Part.capsule(c.radius, c.height),
    Collider3DShape.cylinder => _Part.cylinder(c.radius, c.height / 2),
    _ => _Part.box(0.5, 0.5, 0.5),
  };

  /// Its lines, and the fewer of them a small one is drawn with, if it has
  /// curves to spare.
  final Float32List wire;
  final Float32List? coarse;

  final double x, y, z, ax, ay, az, half;

  /// The ball round it, about its middle.
  final double radius;

  /// Its lines as pairs of points.
  List<(Vector3, Vector3)> lines() {
    Vector3 at(int i) => Vector3(
      x + wire[i] * ax,
      y + wire[i + 1] * ay + wire[i + 3] * half,
      z + wire[i + 2] * az,
    );
    return [for (var i = 0; i < wire.length; i += 8) (at(i), at(i + 4))];
  }
}

/// Outlines of parts one across: eight numbers a line, each end's place
/// from the middle (x, y, z) and which end of a tall part it goes with
/// (-1 the top, 1 the bottom, 0 neither).
abstract final class _Wire {
  static final Float32List box = of([
    for (var i = 0; i < 8; i++)
      for (final bit in [1, 2, 4])
        if (i & bit == 0) (_corner(i), 0, _corner(i | bit), 0),
  ]);

  static final Float32List sphere = _sphere(32), coarseSphere = _sphere(8);
  static final Float32List capsule = _capsule(32), coarseCapsule = _capsule(8);
  static final Float32List cylinder = _cylinder(32),
      coarseCylinder = _cylinder(8);

  static Float32List of(List<(Vector3, double, Vector3, double)> lines) {
    final out = Float32List(lines.length * 8);
    var o = 0;
    for (final (a, atA, b, atB) in lines) {
      for (final (p, end) in [(a, atA), (b, atB)]) {
        out
          ..[o++] = p.x
          ..[o++] = p.y
          ..[o++] = p.z
          ..[o++] = end;
      }
    }
    return out;
  }

  static Vector3 _corner(int i) =>
      Vector3(i & 1 == 0 ? -1 : 1, i & 2 == 0 ? -1 : 1, i & 4 == 0 ? -1 : 1);

  static final Vector3 _x = Vector3(1, 0, 0),
      _y = Vector3(0, 1, 0),
      _z = Vector3(0, 0, 1);

  /// Part of a circle in [steps] lines, from [u] towards [v].
  static List<(Vector3, double, Vector3, double)> _curve(
    Vector3 u,
    Vector3 v,
    double angle,
    int steps,
    double end,
  ) {
    Vector3 at(int k) {
      final a = angle * k / steps;
      return u * math.cos(a) + v * math.sin(a);
    }

    return [for (var k = 0; k < steps; k++) (at(k), end, at(k + 1), end)];
  }

  static Float32List _sphere(int steps) => of([
    for (final (u, v) in [(_x, _y), (_x, _z), (_y, _z)])
      ..._curve(u, v, math.pi * 2, steps, 0),
  ]);

  /// A ring round each end, and four lines from one to the other.
  static List<(Vector3, double, Vector3, double)> _sides(int steps) => [
    for (final end in [-1.0, 1.0]) ..._curve(_x, _z, math.pi * 2, steps, end),
    for (final side in [_x, -_x, _z, -_z]) (side, -1, side, 1),
  ];

  static Float32List _cylinder(int steps) => of(_sides(steps));

  static Float32List _capsule(int steps) => of([
    ..._sides(steps),
    // The two caps, as half rings over the top and under the bottom.
    for (final side in [_x, _z])
      for (final end in [-1.0, 1.0])
        ..._curve(side, _y * end, math.pi, steps ~/ 2, end),
  ]);

  /// A triangle mesh's edges, at most a few thousand of them.
  static List<(Vector3, Vector3)> mesh(Float32List p, Uint32List idx) {
    Vector3 at(int i) => Vector3(p[i * 3], p[i * 3 + 1], p[i * 3 + 2]);
    final int step = math.max(1, idx.length ~/ (3 * 2000));
    return [
      for (var i = 0; i + 2 < idx.length; i += 3 * step) ...[
        (at(idx[i]), at(idx[i + 1])),
        (at(idx[i + 1]), at(idx[i + 2])),
        (at(idx[i + 2]), at(idx[i])),
      ],
    ];
  }

  /// A height field's grid, every few rows on a big one.
  static List<(Vector3, Vector3)> field(
    Float32List h,
    int n,
    double cell,
    Vector3 origin,
  ) {
    if (n < 2 || h.length < n * n) return const [];
    final int step = math.max(1, n ~/ 32);
    Vector3? at(int col, int row) {
      final height = h[row * n + col];
      if (height >= SolidHeightField.holeHeight) return null;
      // Heights are up: +Y is down.
      return Vector3(
        origin.x + col * cell,
        origin.y - height,
        origin.z + row * cell,
      );
    }

    final out = <(Vector3, Vector3)>[];
    for (var row = 0; row < n; row += step) {
      for (var col = 0; col + step < n; col += step) {
        final a = at(col, row), b = at(col + step, row);
        if (a != null && b != null) out.add((a, b));
      }
    }
    for (var col = 0; col < n; col += step) {
      for (var row = 0; row + step < n; row += step) {
        final a = at(col, row), b = at(col, row + step);
        if (a != null && b != null) out.add((a, b));
      }
    }
    return out;
  }
}

/// Line segments in the world, six numbers each (x, y, z of one end, then
/// of the other), in a buffer kept from frame to frame.
final class _Lines {
  Float32List points = Float32List(6 * 256);
  int count = 0;

  Vector3 point(int i) => Vector3(points[i], points[i + 1], points[i + 2]);

  /// Adds [part]'s lines, each point placed by [m]: three columns and the
  /// place they start from. Not in [full], a part with curves gives fewer.
  void add(_Part part, Float64List m, {required bool full}) {
    final from = full ? part.wire : part.coarse ?? part.wire;
    var o = count * 6;
    final need = o + from.length ~/ 4 * 3;
    if (need > points.length) {
      points = Float32List(math.max(points.length * 2, need))
        ..setRange(0, o, points);
    }
    final to = points;
    // The part's own size and place taken into the columns, once.
    final x0 = m[0] * part.ax, x1 = m[1] * part.ax, x2 = m[2] * part.ax;
    final y0 = m[3] * part.ay, y1 = m[4] * part.ay, y2 = m[5] * part.ay;
    final z0 = m[6] * part.az, z1 = m[7] * part.az, z2 = m[8] * part.az;
    final e0 = m[3] * part.half, e1 = m[4] * part.half, e2 = m[5] * part.half;
    final px = part.x, py = part.y, pz = part.z;
    final o0 = m[0] * px + m[3] * py + m[6] * pz + m[9];
    final o1 = m[1] * px + m[4] * py + m[7] * pz + m[10];
    final o2 = m[2] * px + m[5] * py + m[8] * pz + m[11];
    for (var i = 0; i < from.length; i += 4) {
      final x = from[i], y = from[i + 1], z = from[i + 2], end = from[i + 3];
      to[o] = x0 * x + y0 * y + z0 * z + e0 * end + o0;
      to[o + 1] = x1 * x + y1 * y + z1 * z + e1 * end + o1;
      to[o + 2] = x2 * x + y2 * y + z2 * z + e2 * end + o2;
      o += 3;
    }
    count = o ~/ 6;
  }
}
