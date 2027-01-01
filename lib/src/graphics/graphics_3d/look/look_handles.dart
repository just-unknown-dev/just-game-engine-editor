import 'dart:math' as math;

import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

/// Where [transform] puts its entity's own axes, its scale left out when
/// [scaled] is false.
Matrix4 frameOf(TransformComponent transform, {bool scaled = true}) {
  final turn = Quaternion.identity();
  transform.rotationInto(turn);
  return Matrix4.identity()..setFromTrs(
    transform.position,
    turn,
    scaled ? transform.scale : Vector3(1, 1, 1),
  );
}

/// A selected light's reach and a spot's cone, dragged in the viewport.
final class Light3DHandles extends ViewportHandles {
  @override
  String get id => 'graphics.lightReach';

  /// How far a light with no limit is taken to reach: where its handle is.
  static const double unlimited = 5;

  /// The widest a cone opens, either side of its middle.
  static const double widest = 1.5;

  @override
  List<ViewportHandle> handlesOf(Entity entity, EditorScope scope) {
    final light = entity.getComponent<Light3DComponent>();
    final transform = entity.getComponent<TransformComponent>();
    if (light == null ||
        transform == null ||
        light.kind == Light3DKind.directional) {
      return const [];
    }
    final frame = frameOf(transform, scaled: false);
    Vector3 along(double x, double y, double z) {
      final out = Vector3.zero();
      frame.transformDirectionInto(Vector3(x, y, z), out);
      return out..normalize();
    }

    final eye = Vector3.copy(transform.position);
    final reach = light.range > 0 ? light.range : unlimited;
    final ahead = light.kind == Light3DKind.spot
        ? along(0, 0, 1)
        : Vector3(1, 0, 0);
    final end = eye + ahead * reach;
    final handles = [
      ViewportHandle(
        position: end,
        component: light,
        style: ViewportHandleStyle.size,
        tooltip: 'Drag: how far it shines. ${EditorKeys.primaryLabel} snaps',
        onDrag: (drag) {
          final t = drag.alongLine(eye, ahead);
          if (t == null) return;
          light.range = math.max(drag.snapped(t), 0.1);
        },
      ),
    ];
    if (light.kind != Light3DKind.spot) return handles;
    ViewportHandle cone(
      Vector3 side,
      double angle,
      String tip,
      void Function(double angle) set,
    ) => ViewportHandle(
      position: end + side * (reach * math.tan(angle.clamp(0.0, widest))),
      component: light,
      style: ViewportHandleStyle.point,
      tooltip: tip,
      onDrag: (drag) {
        final at = drag.onPlane(end, ahead);
        if (at == null) return;
        set(math.atan(math.max((at - end).dot(side), 0) / reach));
      },
    );
    return [
      ...handles,
      cone(along(1, 0, 0), light.outerConeAngle, 'Drag: how wide the cone is', (
        a,
      ) {
        light.outerConeAngle = a.clamp(0.02, widest);
        light.innerConeAngle = math.min(
          light.innerConeAngle,
          light.outerConeAngle,
        );
      }),
      cone(
        along(-1, 0, 0),
        light.innerConeAngle,
        'Drag: how much of the cone is at full brightness',
        (a) => light.innerConeAngle = a.clamp(0.0, light.outerConeAngle),
      ),
    ];
  }
}

/// The size of a selected area, dragged by its sides: a post-process
/// volume's box, a lake's, a field of grass's. The side opposite stays.
final class Area3DHandles extends ViewportHandles {
  @override
  String get id => 'graphics.areaSize';

  @override
  List<ViewportHandle> handlesOf(Entity entity, EditorScope scope) {
    final transform = entity.getComponent<TransformComponent>();
    if (transform == null) return const [];
    final area = AreaSize.of(entity);
    if (area == null) return const [];
    return FaceHandles.build(
      frame: area.frame(transform),
      boundsOf: () {
        final s = area.size();
        return Aabb3()
          ..setValues(-s.x / 2, -s.y / 2, -s.z / 2, s.x / 2, s.y / 2, s.z / 2);
      },
      axes: [
        FaceAxis(0, (v) => area.set(0, v)),
        if (!area.flat) FaceAxis(1, (v) => area.set(1, v)),
        FaceAxis(2, (v) => area.set(2, v)),
      ],
      moveTo: (origin) => scope.sceneState.setPosition3(entity, origin),
      component: area.component,
      alsoEdits: [transform],
    );
  }
}

/// How large an area is, and how that is set: what [Area3DHandles] drag
/// and the overlay draws.
final class AreaSize {
  AreaSize._(
    this.component,
    this.size,
    this.set, {
    this.flat = true,
    this.turnsOnly = true,
  });

  /// The area [entity] has: a volume with a box, water with an end, grass;
  /// null for none.
  static AreaSize? of(Entity entity) {
    if (entity.getComponent<PostProcessVolumeComponent>() case final v?
        when !v.everywhere) {
      return AreaSize._(
        v,
        () => v.size,
        (axis, value) => v.size = switch (axis) {
          0 => Vector3(value, v.size.y, v.size.z),
          1 => Vector3(v.size.x, value, v.size.z),
          _ => Vector3(v.size.x, v.size.y, value),
        },
        flat: false,
        turnsOnly: false,
      );
    }
    if (entity.getComponent<Water3DComponent>() case final w?
        when w.width > 0 && w.depth > 0) {
      return AreaSize._(
        w,
        () => Vector3(w.width, 0, w.depth),
        (axis, value) => axis == 0 ? w.width = value : w.depth = value,
      );
    }
    if (entity.getComponent<Grass3DComponent>() case final g?) {
      return AreaSize._(
        g,
        () => Vector3(g.width, 0, g.depth),
        (axis, value) => axis == 0 ? g.width = value : g.depth = value,
        turnsOnly: false,
      );
    }
    return null;
  }

  /// Whose size it is.
  final Component component;

  /// Its size along the entity's axes, metres before the entity's scale.
  final Vector3 Function() size;

  /// Sets its size along an axis (0 x, 1 y, 2 z).
  final void Function(int axis, double value) set;

  /// Whether it has no height.
  final bool flat;

  /// Whether the entity's scale leaves it alone: water is as large as it
  /// says.
  final bool turnsOnly;

  /// Its own axes in the world.
  Matrix4 frame(TransformComponent transform) =>
      frameOf(transform, scaled: !turnsOnly);
}
