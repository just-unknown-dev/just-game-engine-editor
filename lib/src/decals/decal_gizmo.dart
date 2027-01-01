import 'package:flutter/painting.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

import 'decal_projection.dart';
import 'decal_stamp_state.dart';

/// Picks a decal entity by its box, not the half-metre cube an entity with
/// nothing drawn has; and lets what is placed pass through it to the
/// surface its decal lies on.
final class DecalRayTest implements EntityRayTest, EntitySurfaceTest {
  /// A test.
  const DecalRayTest();

  // Only an entity with a decal and nothing else drawn: a model's or a
  // shape's own test knows the rest.
  static bool _onlyDecal(Entity entity) {
    var decal = false;
    for (final c in entity.components) {
      if (c is Decal3DComponent) decal = true;
      if (c is ModelComponent || c is Primitive3DComponent) return false;
    }
    return decal;
  }

  @override
  double? distanceTo(Entity entity, Ray3D ray) {
    if (!_onlyDecal(entity)) return null;
    return DecalProjection.of(entity)?.intersect(ray) ?? double.infinity;
  }

  @override
  RayTriangleHit? surfaceHit(Entity entity, Ray3D ray) {
    if (!_onlyDecal(entity)) return null;
    return RayTriangleHit(double.infinity, Vector3(0, -1, 0));
  }
}

/// Draws a selected decal entity's box — where it lays its decal, how far
/// it reaches, which way is up — and, while Stamp decal is in hand, the
/// box a click would make.
final class DecalBoxOverlay extends ViewportOverlay {
  /// The overlay.
  DecalBoxOverlay();

  /// The boxes' colour.
  static const Color color = Color(0xFF7FD4C1);

  @override
  String get id => 'decals.boxes';

  @override
  String get label => 'Decal boxes';

  @override
  Dimensions get dimensions => Dimensions.threeD;

  @override
  GizmoKind get gizmoKind => GizmoKind.aids;

  final Paint _box = Paint()
    ..color = color
    ..strokeWidth = 1.3
    ..style = PaintingStyle.stroke;

  final Paint _ghost = Paint()
    ..color = color.withValues(alpha: 0.55)
    ..strokeWidth = 1
    ..style = PaintingStyle.stroke;

  @override
  void paint(ViewportOverlayContext context) {
    for (final entity in context.world.query([
      TransformComponent,
      Decal3DComponent,
    ])) {
      if (!context.isShown(entity) || !context.isSelected(entity)) continue;
      final box = DecalProjection.of(entity);
      if (box == null) continue;
      final lines = box.lines();
      context.drawLines(lines, lines.length ~/ 6, _box);
    }
    final ghost = DecalStampState.of(context.scope).ghost.value;
    if (ghost != null) {
      final lines = ghost.lines();
      context.drawLines(lines, lines.length ~/ 6, _ghost);
    }
  }
}
