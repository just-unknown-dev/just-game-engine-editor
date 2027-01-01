// Stamping decals in a 3-D scene: Stamp decal is the 3-D designer's (for a
// game with decals), a click lays the decal in hand as an entity facing
// into the surface — on a floor its up away from the view, on a wall the
// world's — standing off it by half its reach, as one undo step; a drag
// lays a row; a stamp goes through other decal entities' boxes to the
// surface; Alt+click picks one up; a decal entity is picked by its box;
// dropping a decal file does what a stamp does; stamped decals are saved
// with the scene and load back; and a saved decal file has the scene's
// decals laid again.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine_editor/just_game_engine_editor.dart';
import 'package:just_game_engine_editor/src/decals/decals.dart';
import 'package:just_game_engine_editor/src/entities/scope_entities.dart';
import 'package:just_game_engine_editor/src/scenes/scene_io.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show NullGpuDevice, rendererNullShaders;

import '../support/test_scope.dart';

const _hole = 'assets/decals/hole.decal.json';
const _arrow = 'assets/decals/arrow.decal.json';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late EditorScope scope;
  late OrbitFlyEditorView view;
  late LevelDesignerSession session;
  var alt = false;

  void write(String path, String text) {
    File('${dir.path}/$path')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('jge_decal_stamp');
    addTearDown(() async {
      // A decal file still being read holds the folder a moment.
      for (var i = 0; i < 50; i++) {
        try {
          dir.deleteSync(recursive: true);
          return;
        } on FileSystemException {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }
    });
    write(_hole, const DecalFile(size: (0.2, 0.2)).encode());
    write(_arrow, DecalPreset.arrow.file.encode());
    final world = World()..initialize();
    Graphics3D.registerDefinitions(world.context);
    scope = testScope(
      world: world,
      modules: [BuiltInDecalsModule(root: dir.path)],
    );
    // The decal files read from the test's project.
    scope.container.registerSingleton<DecalFileCache>(
      DecalFileCache(root: dir.path),
    );
    scope.sceneState.openScene(
      EditorScene(name: 'level', mode: SceneMode.threeD),
    );
    view =
        OrbitFlyEditorView.of(OutputCamera(viewportSize: const Size(400, 400)))
          ..viewportSize = const Size(400, 400)
          ..pivot.setValues(0, 0, 0)
          ..distance = 20
          ..yaw = 0
          ..pitch = -math.pi / 2;
    view.sync();
    alt = false;
    session = LevelDesignerSession(
      scope: scope,
      uniqueName: scope.entities.uniqueName.call,
      onDuplicate: () {},
      onDelete: () {},
      onArray: (_, _) {},
      readModifiers: () => ModifierKeys(alt: alt),
      camera: () => view,
    );
    addTearDown(session.dispose);
    session.setTool(DecalStamp3DTool.toolId);
  });

  Entity floor() {
    final e = scope.world.createEntityWithComponents([
      TransformComponent(position: Vector3(0, 0.5, 0)),
      Cube3DComponent(width: 12, height: 1, depth: 12),
    ], name: 'Floor');
    scope.sceneState.registerEntity(e);
    return e;
  }

  Iterable<Entity> decals() => scope.world.entities.where(
    (e) => e.isAlive && e.hasComponent<Decal3DComponent>(),
  );

  Offset at(Vector3 p) => view.projectToScreen(p)!;
  void press(Vector3 p) => session.onPointerDown(
    Offset.zero,
    32,
    screen: at(p),
    canvasSize: const Size(400, 400),
  );
  void move(Vector3 p) => session.onPointerMove(
    Offset.zero,
    32,
    screen: at(p),
    canvasSize: const Size(400, 400),
  );
  void release(Vector3 p) => session.onPointerUp(
    Offset.zero,
    32,
    screen: at(p),
    canvasSize: const Size(400, 400),
  );
  void click(Vector3 p) {
    press(p);
    release(p);
  }

  Matrix4 worldOf(Entity e) {
    final m = Matrix4.identity();
    e.getComponent<TransformComponent>()!.localToWorldInto(m);
    return m;
  }

  void expectAxis(Matrix4 m, int column, (double, double, double) v) {
    final s = m.storage;
    final o = column * 4;
    expect(s[o], closeTo(v.$1, 1e-6), reason: 'axis $column x');
    expect(s[o + 1], closeTo(v.$2, 1e-6), reason: 'axis $column y');
    expect(s[o + 2], closeTo(v.$3, 1e-6), reason: 'axis $column z');
  }

  test("it is the 3-D designer's, on K, for a game with decals", () {
    final tool = session.tools.byId(DecalStamp3DTool.toolId)!;
    expect(tool.shortcut, 'K');
    expect(tool.dimensions, Dimensions.threeD);
    expect(tool.group, ToolGroups.shapes);
    // A game without 3-D graphics has no decals to stamp.
    final bare = testScope();
    expect(DecalStamp3DTool.isFor(bare), isFalse);
  });

  test('nothing in hand: it says where to choose one', () {
    floor();
    click(Vector3(1, 0, 2));
    expect(decals(), isEmpty);
    expect(session.controller.status.value, contains('DECALS'));
  });

  test('a click on the floor lays a decal entity facing into it, as one '
      'undo step', () {
    floor();
    DecalStampState.of(scope).inHand.value = _hole;
    click(Vector3(1, 0, 2));
    final made = decals().single;
    final c = made.getComponent<Decal3DComponent>()!;
    expect(c.decal, _hole);
    expect(c.scale, 1);
    expect(c.reach, 0.5);
    expect(made.name, startsWith('hole'));
    final m = worldOf(made);
    // Half its reach above the floor (up is -Y), its +Z down into it.
    expect(m.storage[12], closeTo(1, 1e-6));
    expect(m.storage[13], closeTo(-0.25, 1e-6));
    expect(m.storage[14], closeTo(2, 1e-6));
    expectAxis(m, 2, (0, 1, 0));
    // Its up (-Y) lies on the floor, pointing up the screen.
    final s = m.storage;
    final up = Vector3(-s[4], -s[5], -s[6]);
    expect(up.y, closeTo(0, 1e-6));
    final from = at(Vector3(1, 0, 2));
    final to = at(Vector3(1, 0, 2) + up * 0.5);
    expect(to.dy, lessThan(from.dy - 1));
    expect((to.dx - from.dx).abs(), lessThan(0.5));
    expect(scope.sceneState.selectedEntity.value, made);
    expect(scope.history.undoEntries, hasLength(1));
    scope.history.undo();
    expect(decals(), isEmpty);
    scope.history.redo();
    expect(decals().single.getComponent<Decal3DComponent>()!.decal, _hole);
  });

  test('on a wall: standing off it, facing into it, its up the world\'s', () {
    final wall = scope.world.createEntityWithComponents([
      TransformComponent(position: Vector3(0, -2, 3.5)),
      Cube3DComponent(width: 12, height: 4, depth: 1),
    ], name: 'Wall');
    scope.sceneState.registerEntity(wall);
    view
      ..pivot.setValues(0, -2, 0)
      ..distance = 10
      ..yaw = 0
      ..pitch = 0;
    view.sync();
    // Wherever the orbit puts the eye, it looks at the wall's front (-Z).
    final ray = view.screenToRay(at(Vector3(0.5, -2, 3)));
    expect(ray.direction.z, greaterThan(0), reason: 'looking along +Z');
    final state = DecalStampState.of(scope)
      ..inHand.value = _hole
      ..reach.value = 1
      ..scale.value = 2;
    click(Vector3(0.5, -2, 3));
    final made = decals().single;
    expect(made.getComponent<Decal3DComponent>()!.scale, 2);
    final m = worldOf(made);
    expect(m.storage[14], closeTo(2.5, 1e-6), reason: 'half its reach off');
    expectAxis(m, 2, (0, 0, 1));
    // The world's up (-Y) is the decal's: the entity's +Y is down.
    expectAxis(m, 1, (0, 1, 0));
    expect(state.ghost.value, isNotNull, reason: 'the next one is shown');
  });

  test('on a floor seen at a slant, every stamp points the same way: away', () {
    floor();
    view
      ..pivot.setValues(0, 0, 2)
      ..distance = 8
      ..yaw = 0
      ..pitch = -0.6;
    view.sync();
    DecalStampState.of(scope).inHand.value = _arrow;
    click(Vector3(-2.5, 0, 3));
    click(Vector3(2.5, 0, 1));
    final ups = [
      for (final e in decals())
        () {
          final s = worldOf(e).storage;
          return Vector3(-s[4], -s[5], -s[6]);
        }(),
    ];
    expect(ups, hasLength(2));
    expect(ups[0].dot(ups[1]), closeTo(1, 1e-9), reason: 'one way');
    // Away from the view: the way it looks, laid on the floor.
    final look = view.screenToRay(view.viewportSize.center(Offset.zero));
    expect(ups[0].dot(look.direction), greaterThan(0.5));
  });

  test('a drag lays a row a decal\'s width apart, as one undo step', () async {
    floor();
    // Read as the DECALS section reads it.
    await DecalFileCache.of(scope).fileOf(_hole);
    DecalStampState.of(scope).inHand.value = _hole;
    session.controller.snapEnabled.value = false;
    press(Vector3(0, 0, 0));
    for (var i = 1; i <= 20; i++) {
      move(Vector3(i / 20, 0, 0));
    }
    release(Vector3(1, 0, 0));
    // 0.2 m apart over a metre: the first and five more.
    expect(decals(), hasLength(6));
    expect(scope.history.undoEntries, hasLength(1));
    expect(scope.history.undoEntries.single.label, 'Stamp 6 × hole');
    scope.history.undo();
    expect(decals(), isEmpty);
  });

  test("a stamp goes through another decal's box to the surface", () {
    floor();
    DecalStampState.of(scope).inHand.value = _hole;
    click(Vector3(1, 0, 2));
    click(Vector3(1.02, 0, 2));
    final ys = [for (final e in decals()) worldOf(e).storage[13]];
    expect(ys, [closeTo(-0.25, 1e-6), closeTo(-0.25, 1e-6)]);
  });

  test("Alt+click picks up a decal entity's decal", () {
    floor();
    final state = DecalStampState.of(scope)..inHand.value = _arrow;
    click(Vector3(1, 0, 2));
    state.inHand.value = _hole;
    alt = true;
    click(Vector3(1, 0, 2));
    expect(state.inHand.value, _arrow);
    expect(decals(), hasLength(1), reason: 'nothing made');
    click(Vector3(-4, 0, -4));
    expect(session.controller.status.value, contains('No decal'));
  });

  test('a decal entity is picked by its box, over the floor beneath', () {
    final ground = floor();
    DecalStampState.of(scope).inHand.value = _hole;
    click(Vector3(1, 0, 2));
    final made = decals().single;
    final picker = RayEntityPicker(tests: () => scope.pickTests);
    final candidates = [ground, made];
    // Its box is half a metre square until it is laid (no engine here).
    expect(picker.pickAt(view, at(Vector3(1.1, 0, 2.1)), candidates), made);
    expect(picker.pickAt(view, at(Vector3(3, 0, 2)), candidates), ground);
    final box = DecalProjection.of(made)!;
    expect(box.contains(Vector3(1, 0, 2)), isTrue);
    expect(box.contains(Vector3(1, -0.6, 2)), isFalse);
    // Its box: twelve edges, the reach's arrow, the up tick.
    expect(box.lines().length, 17 * 6);
  });

  test('a decal file dropped on a surface makes what a stamp makes', () {
    floor();
    final module = scope.modules.byId(BuiltInDecalsModule.moduleId)!;
    final kind = module.assetKinds.single;
    expect(kind.endings, [DecalFile.ending]);
    expect(kind.dropsIn, Dimensions.threeD);
    Entity? placed;
    final drop = AssetDrop(
      scope: scope,
      path: _arrow,
      at: Vector3(2, 0, 1),
      mode: SceneMode.threeD,
      surface: SurfacePoint(Vector3(2, 0, 1), Vector3(0, -1, 0)),
      place: (components, name) => placed = scope.world
          .createEntityWithComponents(components, name: name),
    );
    kind.drop!(drop);
    final c = placed!.getComponent<Decal3DComponent>()!;
    expect(c.decal, _arrow);
    expect(placed!.name, 'arrow');
    expectAxis(worldOf(placed!), 2, (0, 1, 0));
  });

  test('stamped decals are saved with the scene and load back', () async {
    floor();
    DecalStampState.of(scope)
      ..inHand.value = _arrow
      ..scale.value = 1.5
      ..spin.value = 90;
    click(Vector3(1, 0, 2));
    final before = worldOf(decals().single);
    final scenes = Directory('${dir.path}/scenes')..createSync();
    scope.container.registerSingleton<SceneStore>(
      SceneStore(root: scenes.path, codec: scope.codec),
      override: true,
    );
    final io = SceneIO(
      scope: scope,
      world: () => scope.world,
      sceneState: scope.sceneState,
    );
    expect(await io.save(), isTrue);
    final saved = File('${scenes.path}/level.scene.json').readAsStringSync();
    expect(saved, contains('Decal3DComponent'));
    expect(await io.open('level'), isTrue);
    final back = decals().single;
    final c = back.getComponent<Decal3DComponent>()!;
    expect(c.decal, _arrow);
    expect(c.scale, 1.5);
    expect(c.reach, 0.5);
    final after = worldOf(back);
    for (var i = 0; i < 16; i++) {
      expect(after.storage[i], closeTo(before.storage[i], 1e-6), reason: '$i');
    }
  });

  test(
    'a decal file saved: the scene\'s decals laying it are laid again',
    () async {
      // A real engine laying the decals, on a device that draws nothing.
      final service = Graphics3D(
        device: NullGpuDevice(shaders: rendererNullShaders),
      );
      final engine = Engine(config: EngineConfig(services: [service]));
      await engine.initialize();
      addTearDown(engine.dispose);
      var file = const DecalFile(size: (0.4, 0.4));
      service.models.readOverride = (path) async =>
          Uint8List.fromList(utf8.encode(file.encode()));
      final world = engine.world;
      world.createEntityWithComponents([
        TransformComponent(position: Vector3(0, 0.5, 0)),
        Cube3DComponent(width: 6, height: 1, depth: 6),
      ]);
      final stamp = world.createEntityWithComponents(
        DecalStamps.componentsFor(
          _hole,
          SurfacePoint(Vector3(0, 0, 0), Vector3(0, -1, 0)),
        ),
      );
      final eye = Vector3(0, -6, -0.01);
      final camera = Render3DView()..lookAt(eye, Vector3.zero());
      final frame = FrameView()
        ..viewportSize = const Size(64, 64)
        ..isPlanar = false;
      frame.view.setFrom(camera.view);
      frame.projection.setPerspectiveYDown(math.pi / 3, 1, 0.1, 100);
      frame.viewProjection.setProduct(frame.projection, frame.view);
      frame.cameraPosition.setFrom(eye);
      final system = world.systems.whereType<Decals3DSystem>().single;
      Future<void> frames() async {
        for (var i = 0; i < 4; i++) {
          system.update(0);
          service.sceneRenderer.update(frame);
          await Future<void>.delayed(Duration.zero);
        }
      }

      await frames();
      final c = stamp.getComponent<Decal3DComponent>()!;
      final first = c.laid!;
      expect(first.isLaid, isTrue, reason: 'laid on the floor while editing');
      expect(first.width, closeTo(0.4, 1e-9));
      // Its picking box is the decal it laid.
      final box = DecalProjection.of(stamp)!;
      expect(box.halfWidth, closeTo(0.2, 1e-9));

      file = const DecalFile(size: (0.8, 0.8));
      BuiltInDecalsModule.relay(service.decals, world, _hole);
      await frames();
      expect(first.isAlive, isFalse);
      expect(c.laid!.isLaid, isTrue);
      expect(c.laid!.width, closeTo(0.8, 1e-9), reason: 'the new file');
    },
  );
}
