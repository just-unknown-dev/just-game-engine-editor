import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

/// Where a decal entity lays its decal: a box from the entity along its
/// forward (+Z) as far as its [Decal3DComponent.reach], as wide and tall as
/// the decal — what [Decals3DSystem] cuts the surfaces with.
final class DecalProjection {
  /// A box from [origin] along [forward], [reach] deep, its decal's
  /// [right] and [up] across it (each unit length).
  DecalProjection({
    required this.origin,
    required this.right,
    required this.up,
    required this.forward,
    required this.halfWidth,
    required this.halfHeight,
    required this.reach,
  });

  /// Where the entity is: the middle of the box's near face.
  final Vector3 origin;

  /// The decal's right, its up (the entity's -Y) and the way it is laid
  /// (the entity's +Z, into what it lands on).
  final Vector3 right, up, forward;

  /// Half the decal's width and height, metres.
  final double halfWidth, halfHeight;

  /// How deep the box is, metres.
  final double reach;

  /// The middle of the box.
  Vector3 get centre => origin + forward * (reach / 2);

  /// [entity]'s box, or null when it has no transform or no decal. Its size
  /// is the decal's as laid; until it is, its file's largest (or half a
  /// metre while the file is read).
  static DecalProjection? of(Entity entity) {
    final transform = entity.getComponent<TransformComponent>();
    final decal = entity.getComponent<Decal3DComponent>();
    if (transform == null || decal == null) return null;
    final m = Matrix4.identity();
    transform.localToWorldInto(m);
    final s = m.storage;
    final right = Vector3(s[0], s[1], s[2]);
    final across = right.length;
    final up = Vector3(-s[4], -s[5], -s[6]);
    final forward = Vector3(s[8], s[9], s[10]);
    if (across < 1e-9 || up.length < 1e-9 || forward.length < 1e-9) {
      return null;
    }
    right.normalize();
    up.normalize();
    forward.normalize();
    final (w, h) = sizeOf(decal, entity.world?.context.decals3D, across);
    return DecalProjection(
      origin: Vector3(s[12], s[13], s[14]),
      right: right,
      up: up,
      forward: forward,
      halfWidth: w / 2,
      halfHeight: h / 2,
      reach: math.max(1e-3, decal.reach),
    );
  }

  /// How wide and tall [decal] lays its decal, metres, its entity [scale]d
  /// so across: as it laid it, else its file's largest (read through
  /// [decals], or [file]), else half a metre square.
  static (double, double) sizeOf(
    Decal3DComponent decal,
    Decals3D? decals,
    double scale, {
    DecalFile? file,
  }) {
    final laid = decal.laid;
    if (laid != null && laid.width > 0) return (laid.width, laid.height);
    file = decals?.files.dataOf(decal.decal)?.file ?? file;
    final k = decal.scale * scale;
    if (file == null) return (0.5 * k, 0.5 * k);
    final w = file.size.$2 * k;
    return (w, w * file.aspect);
  }

  /// Where [ray] enters the box, in units of its direction; null when it
  /// misses (or starts inside it).
  double? intersect(Ray3D ray) {
    final c = centre;
    final ox = ray.origin.x - c.x,
        oy = ray.origin.y - c.y,
        oz = ray.origin.z - c.z;
    final d = ray.direction;
    var near = double.negativeInfinity, far = double.infinity;
    for (final (axis, half) in [
      (right, halfWidth),
      (up, halfHeight),
      (forward, reach / 2),
    ]) {
      final o = axis.x * ox + axis.y * oy + axis.z * oz;
      final v = axis.x * d.x + axis.y * d.y + axis.z * d.z;
      if (v.abs() < 1e-12) {
        if (o.abs() > half) return null;
        continue;
      }
      var t0 = (-half - o) / v, t1 = (half - o) / v;
      if (t0 > t1) (t0, t1) = (t1, t0);
      near = math.max(near, t0);
      far = math.min(far, t1);
      if (near > far) return null;
    }
    if (far < 0 || near < 0) return null;
    return near;
  }

  /// Whether [point] is inside the box.
  bool contains(Vector3 point) {
    final c = centre;
    final px = point.x - c.x, py = point.y - c.y, pz = point.z - c.z;
    double along(Vector3 a) => (a.x * px + a.y * py + a.z * pz).abs();
    return along(right) <= halfWidth + 1e-6 &&
        along(up) <= halfHeight + 1e-6 &&
        along(forward) <= reach / 2 + 1e-6;
  }

  /// The box's edges and its marks as segments, six numbers each (x, y, z
  /// of one end, then the other), into a list: the twelve edges, an arrow
  /// from the entity to the far face (how far it reaches) and a tick on
  /// the near face's top (which way is up).
  Float32List lines() {
    final out = <double>[];
    void add(Vector3 a, Vector3 b) => out
      ..add(a.x)
      ..add(a.y)
      ..add(a.z)
      ..add(b.x)
      ..add(b.y)
      ..add(b.z);
    final r = right * halfWidth, u = up * halfHeight, f = forward * reach;
    final near = [
      origin - r - u,
      origin + r - u,
      origin + r + u,
      origin - r + u,
    ];
    final far = [for (final p in near) p + f];
    for (var i = 0; i < 4; i++) {
      add(near[i], near[(i + 1) % 4]);
      add(far[i], far[(i + 1) % 4]);
      add(near[i], far[i]);
    }
    // How far it reaches: the entity to the far face, an arrow's head.
    final end = origin + f;
    final head = math.min(reach, math.max(halfWidth, halfHeight)) * 0.35;
    add(origin, end);
    add(end, end - forward * head + right * (head * 0.5));
    add(end, end - forward * head - right * (head * 0.5));
    // Up: a tick out of the near face's top edge.
    final top = origin + u;
    add(top - r * 0.25, top + up * (halfHeight * 0.3));
    add(top + up * (halfHeight * 0.3), top + r * 0.25);
    return Float32List.fromList(out);
  }
}
