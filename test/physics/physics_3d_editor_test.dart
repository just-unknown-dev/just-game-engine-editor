// The editor's built-in 3-D physics: what it adds (only where the engine
// has 3-D physics), the outlines it draws, the checks it makes and their
// fixes.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine_editor/just_game_engine_editor.dart';
import 'package:just_game_engine_editor/src/physics/physics_3d/collider_3d_overlay.dart';
import 'package:just_game_engine_editor/src/physics/physics_3d/physics_3d_checks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  EditorScope scope({bool physics3D = true, SceneMode mode = SceneMode.threeD}) {
    final world = World()..initialize();
    if (physics3D) Physics3D.registerDefinitions(world.context);
    final s = EditorScope(
      builtIns: const [BuiltInEditorModule.new],
      world: world,
    );
    addTearDown(s.dispose);
    s.sceneState.openScene(EditorScene(name: 'deep', mode: mode));
    return s;
  }

  List<SceneProblem> check(EditorScope s) =>
      Physics3DChecks.all(ValidationContext(scope: s, projectRoot: Directory.systemTemp.path));

  test('with 3-D physics it adds the collider outlines, Solid and Trigger, and its checks', () {
    final s = scope();
    expect(s.viewportOverlays.map((o) => o.id), ['audio.ranges', 'lighting.lights2D', 'physics3d.colliders']);
    expect(s.prefabVariants.map((v) => v.id), containsAll(['solid', 'trigger']));
    expect(s.validators, contains(Physics3DChecks.all));
  });

  test('a 2-D project gets none of it', () {
    final s = scope(physics3D: false, mode: SceneMode.twoD);
    expect(s.viewportOverlays.map((o) => o.id), isNot(contains('physics3d.colliders')));
    expect(s.prefabVariants.map((v) => v.id), isNot(contains('solid')));
  });

  test('its checks find nothing in a 2-D scene', () {
    final s = scope(mode: SceneMode.twoD);
    s.world.createEntityWithComponents([TransformComponent(), RigidBody3DComponent()], name: 'Crate');
    expect(check(s), isEmpty);
  });

  test('outlines: a box has twelve edges, rounder shapes their rings', () {
    expect(Collider3DOverlay.shapeLines(Collider3DComponent()), hasLength(12));
    final box = Collider3DOverlay.boxLines(Vector3(1, 2, 3));
    expect(box.every((l) => l.$1.distanceTo(l.$2) > 0), isTrue);
    expect(box.map((l) => l.$1.distanceTo(l.$2)).toSet(), {2, 4, 6});
    final capsule = Collider3DOverlay.capsuleLines(0.5, 2);
    final ys = [for (final (a, b) in capsule) ...[a.y, b.y]];
    expect(ys.reduce((a, b) => a < b ? a : b), closeTo(-1, 1e-9), reason: 'its caps reach the full height');
    expect(ys.reduce((a, b) => a > b ? a : b), closeTo(1, 1e-9));
  });

  group('outlines drawn', () {
    const size = ui.Size(800, 600);

    Entity box(EditorScope s, Vector3 at, {Vector3? half, Vector3? turn}) => s.world.createEntityWithComponents([
          TransformComponent(position: at),
          Collider3DComponent(size: (half ?? Vector3(0.5, 0.5, 0.5)) * 2, rotation: turn),
        ]);

    /// The lines drawn from 10 m before the middle, looking along +Z.
    (List<ui.Offset>, ViewportOverlayContext) paint(EditorScope s, {Set<Entity> hidden = const {}, bool all = true}) {
      final view = OrbitFlyEditorView.of(OutputCamera())
        ..pivot.setZero()
        ..distance = 10
        ..yaw = 0
        ..pitch = 0
        ..viewportSize = size
        ..sync();
      final context = ViewportOverlayContext(
        canvas: ui.Canvas(ui.PictureRecorder()),
        size: size,
        view: view,
        scope: s,
        isShown: (e) => !hidden.contains(e),
      );
      final overlay = Collider3DOverlay()
        ..all = all
        ..paint(context);
      return ([
        for (final (a, b) in overlay.linesOf(context))
          for (final p in [a, b]) context.project(p)!,
      ], context);
    }

    test("the selection's, with those of what is part of it, unless all are "
        'asked for', () {
      final s = scope();
      Entity box(double x, [Entity? parent]) => s.world.createEntityWithComponents([
        TransformComponent(position: Vector3(x, 0, 0)),
        Collider3DComponent(size: Vector3(0.2, 0.2, 0.2)),
        if (parent != null) ParentComponent(parentId: parent.id),
      ], name: 'Box $x');
      final car = box(-0.5), other = box(0.5);
      final wheel = box(0, car);
      car.addComponent(ChildrenComponent()..childIds.add(wheel.id));
      expect(paint(s, all: false).$1, isEmpty);
      s.sceneState.selectEntity(car);
      expect(paint(s, all: false).$1, hasLength(48), reason: 'two boxes');
      s.sceneState.selectEntity(other);
      expect(paint(s, all: false).$1, hasLength(24));
      expect(paint(s).$1, hasLength(72));
    });

    test('each where its collider is: turned, sized and moved with its entity', () {
      final s = scope();
      final e = s.world.createEntityWithComponents([
        TransformComponent(position: Vector3(1, -0.5, 2), euler: Vector3(0.3, 0.8, -0.2)),
        Collider3DComponent(
          size: Vector3(1, 2, 3),
          offset: Vector3(0.4, -0.2, 0.1),
          rotation: Vector3(0.5, -0.4, 0.9),
          scale: Vector3(1.5, 0.5, 2),
        ),
      ]);
      final (points, context) = paint(s);
      // By hand: scaled, turned and moved in the entity, then as it is.
      final c = e.getComponent<Collider3DComponent>()!;
      final matrix = Matrix4.identity();
      e.getComponent<TransformComponent>()!.localToWorldInto(matrix);
      final turn = Quaternion.euler(c.rotation.x, c.rotation.y, c.rotation.z);
      final expected = <ui.Offset>[];
      for (final (a, b) in Collider3DOverlay.boxLines(Vector3(0.5, 1, 1.5))) {
        for (final p in [a, b]) {
          final at = Vector3(p.x * 1.5, p.y * 0.5, p.z * 2);
          turn.rotate(at);
          at.add(c.offset);
          matrix.transformPointInto(at, at);
          expected.add(context.project(at)!);
        }
      }
      expect(points, hasLength(24));
      for (var i = 0; i < points.length; i++) {
        expect((points[i] - expected[i]).distance, lessThan(0.01));
      }
    });

    test('one off the screen or too small to see is left out; a selected one is not', () {
      final s = scope();
      box(s, Vector3.zero());
      box(s, Vector3(300, 0, 0));
      box(s, Vector3(0, 0, -40));
      final far = box(s, Vector3(0, 0, 900));
      expect(paint(s).$1, hasLength(24));
      s.sceneState.selectEntity(far);
      expect(paint(s).$1, hasLength(48));
    });

    test('a wood is drawn trunk by trunk, the far ones with fewer lines', () {
      final s = scope();
      Entity wood(List<SolidPart> trunks) => s.world.createEntityWithComponents([
            TransformComponent(),
            Collider3DComponent(shape: Collider3DShape.matchShape),
            _Wood(trunks),
          ]);
      SolidCapsule trunk(double x, double z) => SolidCapsule(1, 0.2, x: x, z: z);
      final full = Collider3DOverlay.partLines(trunk(0, 0)).length * 2;
      final one = wood([trunk(0, 0)]);
      expect(paint(s).$1, hasLength(full));
      s.world.destroyEntity(one);
      wood([trunk(0, 0), trunk(200, 0), trunk(0, -30), trunk(0, 1500)]);
      expect(paint(s).$1, hasLength(full), reason: 'aside, behind and a speck: none of them');
      wood([trunk(0, 60), trunk(2, 60)]);
      final more = paint(s).$1.length - full;
      expect(more, inInclusiveRange(2, full), reason: 'two far ones cost less than a near one');
    });

    test('an edge askew in a stretched parent stays while it is in view', () {
      final s = scope();
      // Turned by an eighth in an entity stretched along x: its long corner
      // reaches farther than any of its sides grew.
      s.world.createEntityWithComponents([
        TransformComponent(position: Vector3(33, 0, 0), scale: Vector3(20, 1, 1)),
        Collider3DComponent(size: Vector3(2, 0.02, 2), rotation: Vector3(0, math.pi / 4, 0)),
      ]);
      final (points, _) = paint(s);
      expect(points.any((p) => (ui.Offset.zero & size).contains(p)), isTrue);
    });

    test('one partly in view is drawn, a hidden one is not', () {
      final s = scope();
      final wall = box(s, Vector3(30, 0, 0), half: Vector3(28, 1, 1));
      expect(paint(s).$1, isNotEmpty);
      expect(paint(s, hidden: {wall}).$1, isEmpty);
    });
  });

  group('checks', () {
    test('a body with no collider; its fix adds one, undoably', () {
      final s = scope();
      final e = s.world.createEntityWithComponents([TransformComponent(), RigidBody3DComponent()], name: 'Crate');
      final problems = check(s);
      expect(problems.single.message, contains('no collider'));
      problems.single.fixes.single.apply();
      expect(e.hasComponent<Collider3DComponent>(), isTrue);
      expect(check(s), isEmpty);
      s.history.undo();
      expect(e.hasComponent<Collider3DComponent>(), isFalse);
    });

    test('a moving body with a mesh shape is an error; the fix makes it a hull', () {
      final s = scope();
      final c = Collider3DComponent(shape: Collider3DShape.mesh, model: 'missing.glb');
      s.world.createEntityWithComponents([TransformComponent(), RigidBody3DComponent(), c], name: 'Rock');
      final problems = check(s);
      final moving = problems.firstWhere((p) => p.message.contains('dynamic body'));
      expect(moving.severity, ProblemSeverity.error);
      expect(problems.any((p) => p.message.contains("isn't there")), isTrue);
      moving.fixes.single.apply();
      expect(c.shape, Collider3DShape.convexHull);
    });

    test('a character with a body too, a hull with no model, a joint to nobody', () {
      final s = scope();
      s.world.createEntityWithComponents([TransformComponent(), CharacterBody3DComponent(), RigidBody3DComponent(), Collider3DComponent()], name: 'Hero');
      s.world.createEntityWithComponents([TransformComponent(), Collider3DComponent(shape: Collider3DShape.convexHull)], name: 'Hull');
      s.world.createEntityWithComponents([
        TransformComponent(),
        Collider3DComponent(),
        RigidBody3DComponent(),
        HingeJoint3DComponent(connectedBody: const EntityTarget.name('Nobody')),
      ], name: 'Door');
      final messages = check(s).map((p) => p.message).toList();
      expect(messages, contains(contains('a character and a rigid body')));
      expect(messages, contains(contains('names no model')));
      expect(messages, contains(contains("isn't in the scene")));
    });
  });
}

/// A shape of these parts.
final class _Wood extends Component implements SolidShapeSource {
  _Wood(this.solidParts);

  @override
  final List<SolidPart> solidParts;

  @override
  Object get solidKey => solidParts;
}
