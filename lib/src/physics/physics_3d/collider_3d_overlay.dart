import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color, Paint, PaintingStyle;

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

  // The outlines of matched shapes, by their key, and of the plain shapes,
  // by shape and size: worked out once each, the least recently drawn
  // let go first. Read only — each line is copied before it is placed.
  final Map<Object, List<(Vector3, Vector3)>> _matched = {};
  final Map<Object, List<(Vector3, Vector3)>> _plain = {};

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
  final Vector3 _a = Vector3.zero(), _b = Vector3.zero();
  final Matrix4 _matrix = Matrix4.identity();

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
    final world = context.world;
    for (final batch in _batches) {
      batch.count = 0;
    }
    final matrix = _matrix;
    final a = _a, b = _b;
    for (final entity in world.query([
      TransformComponent,
      Collider3DComponent,
    ])) {
      if (!context.isShown(entity)) continue;
      final c = entity.getComponent<Collider3DComponent>()!;
      final sensor =
          entity.getComponent<RigidBody3DComponent>()?.isSensor ?? false;
      final batch =
          _batches[(sensor ? 1 : 0) + (context.isSelected(entity) ? 3 : 0)];
      entity.getComponent<TransformComponent>()!.localToWorldInto(matrix);
      final rotation = Quaternion.euler(
        c.rotation.x,
        c.rotation.y,
        c.rotation.z,
      );
      final sx = c.scale.x, sy = c.scale.y, sz = c.scale.z;
      final offset = c.offset;
      void place(Vector3 p) {
        p
          ..x *= sx
          ..y *= sy
          ..z *= sz;
        rotation.rotate(p);
        p.add(offset);
        matrix.transformPointInto(p, p);
      }

      final lines = c.shape == Collider3DShape.matchShape
          ? _matchedLines(
              entity.components.whereType<SolidShapeSource>().firstOrNull,
            )
          : _plainLines(c);
      for (final (from, to) in lines) {
        place(a..setFrom(from));
        place(b..setFrom(to));
        batch.add(a, b);
      }
    }
    for (final entity in world.query([
      TransformComponent,
      CharacterBody3DComponent,
    ])) {
      if (!context.isShown(entity)) continue;
      final ch = entity.getComponent<CharacterBody3DComponent>()!;
      final batch = _batches[2 + (context.isSelected(entity) ? 3 : 0)];
      // Its feet are its position; the capsule stands up from them (-Y).
      final feet = entity.getComponent<TransformComponent>()!.position;
      final lines = _cached(_plain, (
        'character',
        ch.radius,
        ch.height,
      ), () => capsuleLines(ch.radius, ch.height));
      for (final (from, to) in lines) {
        a
          ..setFrom(from)
          ..add(feet)
          ..y -= ch.height / 2;
        b
          ..setFrom(to)
          ..add(feet)
          ..y -= ch.height / 2;
        batch.add(a, b);
      }
    }
    for (var i = 0; i < _batches.length; i++) {
      context.drawLines(_batches[i].points, _batches[i].count, _paints[i]);
    }
  }

  List<(Vector3, Vector3)> _matchedLines(SolidShapeSource? source) {
    if (source == null) return const [];
    return _cached(
      _matched,
      source.solidKey,
      () => [for (final part in source.solidParts) ...partLines(part)],
    );
  }

  /// [c]'s outline, made once for its shape and size.
  List<(Vector3, Vector3)> _plainLines(Collider3DComponent c) => _cached(
    _plain,
    (c.shape, c.size.x, c.size.y, c.size.z, c.radius, c.height),
    () => shapeLines(c),
  );

  /// [key]'s lines in [cache], made by [make] when missing; the cache keeps
  /// the [cacheSize] drawn most recently.
  static List<(Vector3, Vector3)> _cached(
    Map<Object, List<(Vector3, Vector3)>> cache,
    Object key,
    List<(Vector3, Vector3)> Function() make,
  ) {
    final known = cache.remove(key);
    if (known != null) return cache[key] = known;
    if (cache.length >= cacheSize) cache.remove(cache.keys.first);
    return cache[key] = make();
  }

  /// One convex part of a matched shape as line segments in its entity's
  /// own space.
  static List<(Vector3, Vector3)> partLines(SolidPart part) {
    List<(Vector3, Vector3)> at(
      List<(Vector3, Vector3)> lines,
      double x,
      double y,
      double z,
    ) {
      final offset = Vector3(x, y, z);
      return [for (final (a, b) in lines) (a..add(offset), b..add(offset))];
    }

    return switch (part) {
      SolidBox(
        :final halfX,
        :final halfY,
        :final halfZ,
        :final x,
        :final y,
        :final z,
      ) =>
        at(boxLines(Vector3(halfX, halfY, halfZ)), x, y, z),
      SolidSphere(:final radius, :final x, :final y, :final z) => at(
        [
          ..._ring(Vector3.zero(), Vector3(1, 0, 0), Vector3(0, 1, 0), radius),
          ..._ring(Vector3.zero(), Vector3(1, 0, 0), Vector3(0, 0, 1), radius),
          ..._ring(Vector3.zero(), Vector3(0, 1, 0), Vector3(0, 0, 1), radius),
        ],
        x,
        y,
        z,
      ),
      SolidCapsule(
        :final halfHeight,
        :final radius,
        :final x,
        :final y,
        :final z,
      ) =>
        at(capsuleLines(radius, (halfHeight + radius) * 2), x, y, z),
      SolidCylinder(
        :final halfHeight,
        :final radius,
        :final x,
        :final y,
        :final z,
      ) =>
        at(
          [
            ..._ring(
              Vector3(0, -halfHeight, 0),
              Vector3(1, 0, 0),
              Vector3(0, 0, 1),
              radius,
            ),
            ..._ring(
              Vector3(0, halfHeight, 0),
              Vector3(1, 0, 0),
              Vector3(0, 0, 1),
              radius,
            ),
            for (final (dx, dz) in [
              (1.0, 0.0),
              (-1.0, 0.0),
              (0.0, 1.0),
              (0.0, -1.0),
            ])
              (
                Vector3(dx * radius, -halfHeight, dz * radius),
                Vector3(dx * radius, halfHeight, dz * radius),
              ),
          ],
          x,
          y,
          z,
        ),
      SolidHull(:final points) => HullOutline.of(points),
      SolidMesh(:final positions, :final indices) => _meshLines(
        positions,
        indices,
      ),
      SolidHeightField(
        :final heights,
        :final sampleCount,
        :final cellSize,
        :final x,
        :final y,
        :final z,
      ) =>
        _fieldLines(heights, sampleCount, cellSize, Vector3(x, y, z)),
    };
  }

  /// A triangle mesh's edges, at most a few thousand of them.
  static List<(Vector3, Vector3)> _meshLines(Float32List p, Uint32List idx) {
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
  static List<(Vector3, Vector3)> _fieldLines(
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

  static Paint _paint(Color color, bool selected) => Paint()
    ..color = color.withValues(alpha: selected ? 0.95 : 0.35)
    ..strokeWidth = selected ? 1.5 : 1
    ..style = PaintingStyle.stroke;

  /// [c]'s outline as line segments in its own space (before its offset,
  /// rotation and scale). A mesh, hull or height field shows the box its
  /// model or heights fill — here a metre cube, until the shape is built.
  static List<(Vector3, Vector3)> shapeLines(
    Collider3DComponent c,
  ) => switch (c.shape) {
    Collider3DShape.box => boxLines(c.size * 0.5),
    Collider3DShape.sphere => [
      ..._ring(Vector3.zero(), Vector3(1, 0, 0), Vector3(0, 1, 0), c.radius),
      ..._ring(Vector3.zero(), Vector3(1, 0, 0), Vector3(0, 0, 1), c.radius),
      ..._ring(Vector3.zero(), Vector3(0, 1, 0), Vector3(0, 0, 1), c.radius),
    ],
    Collider3DShape.capsule => capsuleLines(c.radius, c.height),
    Collider3DShape.cylinder => [
      ..._ring(
        Vector3(0, -c.height / 2, 0),
        Vector3(1, 0, 0),
        Vector3(0, 0, 1),
        c.radius,
      ),
      ..._ring(
        Vector3(0, c.height / 2, 0),
        Vector3(1, 0, 0),
        Vector3(0, 0, 1),
        c.radius,
      ),
      for (final (x, z) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)])
        (
          Vector3(x * c.radius, -c.height / 2, z * c.radius),
          Vector3(x * c.radius, c.height / 2, z * c.radius),
        ),
    ],
    _ => boxLines(Vector3(0.5, 0.5, 0.5)),
  };

  /// The twelve edges of a box of [half] extents about the origin.
  static List<(Vector3, Vector3)> boxLines(Vector3 half) {
    Vector3 corner(int i) => Vector3(
      i & 1 == 0 ? -half.x : half.x,
      i & 2 == 0 ? -half.y : half.y,
      i & 4 == 0 ? -half.z : half.z,
    );
    return [
      for (var i = 0; i < 8; i++)
        for (final bit in [1, 2, 4])
          if (i & bit == 0) (corner(i), corner(i | bit)),
    ];
  }

  /// A capsule [height] tall overall, about the origin, standing along Y.
  static List<(Vector3, Vector3)> capsuleLines(double radius, double height) {
    final half = math.max(0.0, height / 2 - radius);
    return [
      ..._ring(
        Vector3(0, -half, 0),
        Vector3(1, 0, 0),
        Vector3(0, 0, 1),
        radius,
      ),
      ..._ring(Vector3(0, half, 0), Vector3(1, 0, 0), Vector3(0, 0, 1), radius),
      for (final (x, z) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)])
        (
          Vector3(x * radius, -half, z * radius),
          Vector3(x * radius, half, z * radius),
        ),
      // The two caps, as half rings over the top and under the bottom.
      for (final side in [Vector3(1, 0, 0), Vector3(0, 0, 1)])
        for (final (centre, up) in [
          (Vector3(0, -half, 0), -1.0),
          (Vector3(0, half, 0), 1.0),
        ])
          ..._arc(centre, side, Vector3(0, up, 0), radius),
    ];
  }

  static List<(Vector3, Vector3)> _ring(
    Vector3 centre,
    Vector3 u,
    Vector3 v,
    double r,
  ) => _curve(centre, u, v, r, 0, math.pi * 2, 32);

  static List<(Vector3, Vector3)> _arc(
    Vector3 centre,
    Vector3 across,
    Vector3 out,
    double r,
  ) => _curve(centre, across, out, r, 0, math.pi, 16);

  static List<(Vector3, Vector3)> _curve(
    Vector3 centre,
    Vector3 u,
    Vector3 v,
    double r,
    double from,
    double to,
    int steps,
  ) {
    Vector3 at(int k) {
      final a = from + (to - from) * k / steps;
      return Vector3(
        centre.x + (u.x * math.cos(a) + v.x * math.sin(a)) * r,
        centre.y + (u.y * math.cos(a) + v.y * math.sin(a)) * r,
        centre.z + (u.z * math.cos(a) + v.z * math.sin(a)) * r,
      );
    }

    return [for (var k = 0; k < steps; k++) (at(k), at(k + 1))];
  }
}

/// Line segments in the world, six numbers each (x, y, z of one end, then
/// of the other), in a buffer kept from frame to frame.
final class _Lines {
  Float32List points = Float32List(6 * 256);
  int count = 0;

  void add(Vector3 a, Vector3 b) {
    if ((count + 1) * 6 > points.length) {
      points = Float32List(points.length * 2)..setAll(0, points);
    }
    final o = count * 6;
    points
      ..[o] = a.x
      ..[o + 1] = a.y
      ..[o + 2] = a.z
      ..[o + 3] = b.x
      ..[o + 4] = b.y
      ..[o + 5] = b.z;
    count++;
  }
}
