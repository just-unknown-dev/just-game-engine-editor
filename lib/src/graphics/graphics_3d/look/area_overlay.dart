import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

import 'look_handles.dart';

/// Where a selected area is: a post-process volume's box and, fainter, how
/// far outside it is seen; the edge of a lake or a field of grass.
final class Area3DOverlay extends ViewportOverlay {
  @override
  GizmoKind get gizmoKind => GizmoKind.reach;

  @override
  String get id => 'graphics.areas';

  @override
  String get label => 'Volumes, water and grass';

  @override
  Dimensions get dimensions => Dimensions.threeD;

  static const _volume = Color(0xFFCE93D8);
  static const _water = Color(0xFF4FC3F7);
  static const _grass = Color(0xFFAED581);

  // A corner per bit: x, y, z. Two corners an edge, one bit apart.
  static final List<(int, int)> _edges = [
    for (var a = 0; a < 8; a++)
      for (final bit in const [1, 2, 4])
        if (a & bit == 0) (a, a | bit),
  ];

  final Float32List _points = Float32List(12 * 6);

  @override
  void paint(ViewportOverlayContext context) {
    for (final type in const [
      PostProcessVolumeComponent,
      Water3DComponent,
      Grass3DComponent,
    ]) {
      for (final entity in context.world.query([TransformComponent, type])) {
        if (!context.isShown(entity) || !context.isSelected(entity)) continue;
        final area = AreaSize.of(entity);
        if (area == null || area.component.runtimeType != type) continue;
        final transform = entity.getComponent<TransformComponent>()!;
        final frame = area.frame(transform);
        final color = switch (area.component) {
          PostProcessVolumeComponent() => _volume,
          Water3DComponent() => _water,
          _ => _grass,
        };
        _box(context, frame, area.size(), color, 0.9);
        if (area.component case final PostProcessVolumeComponent v
            when v.blend > 0) {
          // The blend is in metres, the box before its entity's scale.
          final s = transform.scale;
          double out(double size, double scale) =>
              size + 2 * v.blend / (scale.abs() < 1e-6 ? 1 : scale.abs());
          _box(
            context,
            frame,
            Vector3(out(v.size.x, s.x), out(v.size.y, s.y), out(v.size.z, s.z)),
            color,
            0.35,
          );
        }
      }
    }
  }

  void _box(
    ViewportOverlayContext context,
    Matrix4 frame,
    Vector3 size,
    Color color,
    double alpha,
  ) {
    final corner = Vector3.zero(), at = Vector3.zero();
    void put(int index, int o) {
      corner.setValues(
        (index & 1 == 0 ? -0.5 : 0.5) * size.x,
        (index & 2 == 0 ? -0.5 : 0.5) * size.y,
        (index & 4 == 0 ? -0.5 : 0.5) * size.z,
      );
      frame.transformPointInto(corner, at);
      _points
        ..[o] = at.x
        ..[o + 1] = at.y
        ..[o + 2] = at.z;
    }

    for (final (i, (a, b)) in _edges.indexed) {
      put(a, i * 6);
      put(b, i * 6 + 3);
    }
    context.drawLines(
      _points,
      _edges.length,
      Paint()
        ..color = color.withValues(alpha: alpha)
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke,
    );
  }
}
