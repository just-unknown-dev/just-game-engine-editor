import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

import 'decal_projection.dart';

/// What Stamp decal lays, per editor: the decal in hand and how it is set
/// down, and the box a click would make now (drawn over the scene).
final class DecalStampState {
  /// Nothing in hand.
  DecalStampState();

  /// The editor [scope]'s: the same one wherever asked for.
  static DecalStampState of(EditorScope scope) =>
      scope.service(DecalStampState.new, dispose: (s) => s.dispose());

  /// The decal file in hand (project-relative), or null.
  final Signal<String?> inHand = Signal(null, debugLabel: 'decalInHand');

  /// Its size: 1 as its file says.
  final Signal<double> scale = Signal(1.0, debugLabel: 'decalScale');

  /// How far it reaches through what it lands on, metres: the entity
  /// stands half of it off the surface.
  final Signal<double> reach = Signal(0.5, debugLabel: 'decalReach');

  /// Its turn about the surface's facing, degrees.
  final Signal<double> spin = Signal(0.0, debugLabel: 'decalSpin');

  /// A random turn for each, up to this far either way, degrees.
  final Signal<double> randomTurn = Signal(0.0, debugLabel: 'decalTurn');

  /// The box a click would make now; null when none would.
  final Signal<DecalProjection?> ghost = Signal(null, debugLabel: 'decalGhost');

  /// Lets its signals go.
  void dispose() {
    inHand.dispose();
    scale.dispose();
    reach.dispose();
    spin.dispose();
    randomTurn.dispose();
    ghost.dispose();
  }
}

/// How a decal stamped on a surface is made: an entity standing off the
/// surface by half its reach, its forward (+Z) into the surface, with a
/// [Decal3DComponent] — saved with the scene, laid by the engine.
abstract final class DecalStamps {
  /// The surface's up: the world's (-Y) laid on a wall; on a floor or a
  /// ceiling, [toward] laid on it — the view's way, so a road's arrow points
  /// away from it ([viewUp]) — else +Z.
  static Vector3 upOn(Vector3 normal, {Vector3? toward}) {
    final n = Vector3.copy(normal)..normalize();
    Vector3 lay(Vector3 v) => v - n * v.dot(n);
    var up = n.y.abs() > 0.95
        ? lay(toward ?? Vector3(0, 0, 1))
        : lay(Vector3(0, -1, 0));
    if (up.length < 1e-6) up = lay(Vector3(0, 0, 1));
    if (up.length < 1e-6) up = lay(Vector3(1, 0, 0));
    return up..normalize();
  }

  /// The rotation that faces an entity's forward (+Z) into a surface
  /// facing [normal], its up (-Y) along [up] turned [spinDegrees] about
  /// the facing.
  static Quaternion turnInto(Vector3 normal, Vector3 up, double spinDegrees) {
    final n = Vector3.copy(normal)..normalize();
    final a = spinDegrees * math.pi / 180;
    // Turned about the facing as the engine turns a decal: its right and up
    // in the surface.
    final plainRight = up.cross(n)..normalize();
    final u = (up * math.cos(a) - plainRight * math.sin(a))..normalize();
    final r = u.cross(n)..normalize();
    final f = -n;
    // Columns: +X right, +Y down the decal (-up), +Z into the surface.
    return Quaternion.identity()
      ..setFromRotationElements(r.x, -u.x, f.x, r.y, -u.y, f.y, r.z, -u.z, f.z);
  }

  /// Which way [view] looks along the surface at [at]: up its screen
  /// through the middle of the view — the same wherever on the surface a
  /// click lands (up the screen at the click itself leans outward with
  /// perspective). Looking straight down that is the screen's up; looking
  /// across, the way the view looks. Null when the surface is seen edge on.
  static Vector3? viewUp(EditorView view, SurfacePoint at) {
    final middle = view.viewportSize.center(Offset.zero);
    final n = at.normal;
    Vector3? meet(Offset screen) {
      final ray = view.screenToRay(screen);
      final d = n.dot(ray.direction);
      if (d.abs() < 1e-9) return null;
      final t = n.dot(at.position - ray.origin) / d;
      if (!t.isFinite || t < 0) return null;
      return ray.origin + ray.direction * t;
    }

    final from = meet(middle), to = meet(middle - const Offset(0, 12));
    if (from == null || to == null) {
      // The plane is not under the middle of the view: the way it looks.
      final ray = view.screenToRay(middle);
      final along = ray.direction - n * ray.direction.dot(n);
      return along.length < 1e-9 ? null : along;
    }
    final up = to - from;
    return up.length < 1e-9 ? null : up;
  }

  /// The components of a decal entity laying [path] on [at]: [scale] times
  /// its size, reaching [reach] metres, turned [spinDegrees] about the
  /// surface's facing from its up ([upOn], leaning [toward]).
  static List<Component> componentsFor(
    String path,
    SurfacePoint at, {
    double scale = 1,
    double reach = 0.5,
    double spinDegrees = 0,
    Vector3? toward,
  }) {
    final n = Vector3.copy(at.normal)..normalize();
    final transform = TransformComponent(
      position: at.position + n * (reach / 2),
    )..setRotation(turnInto(n, upOn(n, toward: toward), spinDegrees));
    return [
      transform,
      Decal3DComponent(decal: path, scale: scale, reach: reach),
    ];
  }

  /// The box [componentsFor] would lay, as big as [file] (its largest) or
  /// what [decals] has read of it.
  static DecalProjection projectionFor(
    String path,
    SurfacePoint at, {
    Decals3D? decals,
    DecalFile? file,
    double scale = 1,
    double reach = 0.5,
    double spinDegrees = 0,
    Vector3? toward,
  }) {
    final n = Vector3.copy(at.normal)..normalize();
    final up0 = upOn(n, toward: toward);
    final q = turnInto(n, up0, spinDegrees);
    final right = Vector3(1, 0, 0), up = Vector3(0, -1, 0);
    final forward = Vector3(0, 0, 1);
    q
      ..rotate(right)
      ..rotate(up)
      ..rotate(forward);
    final (w, h) = DecalProjection.sizeOf(
      Decal3DComponent(decal: path, scale: scale, reach: reach),
      decals,
      1,
      file: file,
    );
    return DecalProjection(
      origin: at.position + n * (reach / 2),
      right: right,
      up: up,
      forward: forward,
      halfWidth: w / 2,
      halfHeight: h / 2,
      reach: reach,
    );
  }

  /// [path]'s file name without its ending: `bullet_hole`.
  static String stemOf(String path) {
    final name = path.substring(path.lastIndexOf('/') + 1);
    return name.toLowerCase().endsWith(DecalFile.ending)
        ? name.substring(0, name.length - DecalFile.ending.length)
        : name;
  }
}
