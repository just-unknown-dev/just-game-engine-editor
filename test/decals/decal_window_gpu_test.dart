@Tags(['gpu'])
library;

// Decals on a real GPU. The decal window's preview draws the decal laid on
// its stage (the picture changes where they lie: taking them away changes
// it back), and pictures of the window are saved to build/decal_window/ —
// the workspace's sample decals where this package is in the workspace,
// and presets. Then decals stamped with Stamp decal into an engine's 3-D
// scene, drawn by the engine: build/decal_window/stamped.png.
//
//   dart run tool/test_gpu.dart test/decals/decal_window_gpu_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine_editor/just_game_engine_editor.dart';
import 'package:just_game_engine_editor/src/decals/decals.dart';
import 'package:just_game_engine_editor/src/entities/scope_entities.dart';
import 'package:just_graphics_engine/testing.dart';

/// One picture of the window: a decal, how it is lit, how close.
final class _Shot {
  const _Shot(
    this.name,
    this.text, {
    this.lighting = DecalLighting.studio,
    this.zoom = 0,
    this.yaw = 0,
  });

  final String name;
  final String text;
  final DecalLighting lighting;
  final int zoom;
  final double yaw;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final skip = gpuUnavailableReason();
  final samples = Directory('../../assets/decals');
  late Directory dir;

  setUpAll(() async {
    // Real letters, not the test font's boxes: Roboto and the icons, from
    // the Flutter SDK the test runs with.
    final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
    final fonts = Directory('${artifacts.path}/material_fonts');
    if (!fonts.existsSync()) return;
    Future<void> load(String family, List<String> files) async {
      final loader = FontLoader(family);
      for (final f in files) {
        final file = File('${fonts.path}/$f');
        if (!file.existsSync()) continue;
        loader.addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())),
        );
      }
      await loader.load();
    }

    await load('Roboto', [
      'roboto-regular.ttf',
      'roboto-medium.ttf',
      'roboto-bold.ttf',
    ]);
    await load('MaterialIcons', ['materialicons-regular.otf']);
  });

  setUp(() {
    dir = Directory.systemTemp.createTempSync('jge_decal_window');
  });

  tearDown(() async {
    for (var i = 0; i < 50; i++) {
      try {
        dir.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
  });

  String sample(String file) =>
      File('${samples.path}/$file').readAsStringSync();

  final shots = [
    if (samples.existsSync()) ...[
      _Shot('bullet_hole', sample('bullet_hole.decal.json'), zoom: 3),
      _Shot(
        'bullet_hole_metal',
        sample('bullet_hole_metal.decal.json'),
        zoom: 3,
        yaw: 0.3,
      ),
    ],
    _Shot('scorch', DecalPreset.scorch.file.encode()),
    _Shot(
      'crack',
      DecalPreset.crack.file.encode(),
      lighting: DecalLighting.grazing,
      zoom: 1,
    ),
    _Shot('splat', DecalPreset.splat.file.encode(), zoom: 1),
    _Shot('grime', DecalPreset.grime.file.encode()),
    _Shot(
      'puddle',
      DecalPreset.puddle.file.encode(),
      lighting: DecalLighting.noon,
    ),
    _Shot('road_arrow', DecalPreset.arrow.file.encode()),
    _Shot(
      'footprint_night',
      DecalPreset.footprint.file.encode(),
      lighting: DecalLighting.night,
      zoom: 1,
    ),
  ];

  Future<ui.Image> capture(WidgetTester tester, GlobalKey boundary) async {
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    return (await tester.runAsync(() => render.toImage()))!;
  }

  Future<Uint8List> rgba(WidgetTester tester, ui.Image image) async {
    final data = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    return data.buffer.asUint8List();
  }

  // Frames pumped while the GPU works.
  // Until the last picture asked for is drawn, however long the GPU takes (a
  // software one a quarter of a second each).
  Future<void> settle(
    WidgetTester tester,
    DecalPreviewRenderer renderer,
  ) async {
    var still = 0;
    for (var i = 0; i < 400 && still < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      still = (renderer.made?.framesInFlight ?? 0) == 0 ? still + 1 : 0;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
    }
    await tester.pump(const Duration(milliseconds: 16));
  }

  for (final shot in shots) {
    testWidgets('the window on ${shot.name}', (tester) async {
      final file = '${shot.name}.decal.json';
      File('${dir.path}/$file').writeAsStringSync(shot.text);
      tester.view.physicalSize = const Size(1640, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final scope = EditorScope(
        world: World()..initialize(),
        modules: const [],
      );
      addTearDown(scope.dispose);
      final renderer = DecalPreviewRenderer(root: dir.path);
      final key = GlobalKey<DecalWorkspaceState>();
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(brightness: Brightness.dark),
            home: Scaffold(
              body: DecalWorkspace(
                key: key,
                path: file,
                root: dir.path,
                renderer: renderer,
                workspace: WorkspaceContext(
                  scope: scope,
                  onClose: () {},
                  path: file,
                ),
                loadOnStart: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      final state = key.currentState!;
      await tester.runAsync(state.load);
      for (var i = 0; i < 40 && !state.previewHasPicture; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(state.previewHasPicture, isTrue, reason: 'drawn on the GPU');
      // Still, for a picture that holds.
      state
        ..setMoving(false)
        ..setLighting(shot.lighting);
      for (var i = 0; i < shot.zoom; i++) {
        state.zoomBy(1);
      }
      await settle(tester, renderer);
      final preview = state.previewDecals;
      expect(preview.liveDecals, greaterThan(0));
      expect(preview.meshes, greaterThan(0));
      expect(state.drawCalls, greaterThan(preview.meshes));
      final triangles = preview.triangles, meshes = preview.meshes;
      final marked = await capture(tester, boundary);
      final png = (await tester.runAsync(
        () => marked.toByteData(format: ui.ImageByteFormat.png),
      ))!;
      final out = File('build/decal_window/${shot.name}.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png.buffer.asUint8List());
      // Taken away, the stage is as it was where they lay.
      final withDecals = await rgba(tester, marked);
      state.clearDecals();
      await settle(tester, renderer);
      final bare = await capture(tester, boundary);
      final without = await rgba(tester, bare);
      final area = tester.getRect(find.byKey(const ValueKey('preview:area')));
      var changed = 0;
      for (var y = area.top.toInt() + 40; y < area.bottom - 40; y += 2) {
        for (var x = area.left.toInt(); x < area.right; x += 2) {
          final o = (y * marked.width + x) * 4;
          final d =
              (withDecals[o] - without[o]).abs() +
              (withDecals[o + 1] - without[o + 1]).abs() +
              (withDecals[o + 2] - without[o + 2]).abs();
          if (d > 24) changed++;
        }
      }
      marked.dispose();
      bare.dispose();
      // ignore: avoid_print
      print(
        'DECAL WINDOW ${shot.name}: $triangles triangles, $meshes meshes, '
        '$changed px changed → ${out.path}',
      );
      expect(changed, greaterThan(40), reason: 'decals in ${out.path}');
      await tester.pumpWidget(const SizedBox());
    }, skip: skip != null);
  }

  // A plain test: an engine is driven outside the widget tester's clock.
  test('decals stamped in a scene, drawn by the engine', () async {
    const size = 640;
    Directory('${dir.path}/assets/decals').createSync(recursive: true);
    const arrow = 'assets/decals/arrow.decal.json';
    const scorch = 'assets/decals/scorch.decal.json';
    const crack = 'assets/decals/crack.decal.json';
    for (final (path, file) in [
      (arrow, DecalPreset.arrow.file),
      (scorch, DecalPreset.scorch.file),
      (crack, DecalPreset.crack.file),
    ]) {
      File('${dir.path}/$path').writeAsStringSync(file.encode());
    }
    final service = Graphics3D();
    final engine = Engine(config: EngineConfig(services: [service]));
    await engine.initialize();
    addTearDown(engine.dispose);
    expect(service.isSupported, isTrue, reason: service.unsupportedReason);
    service.models.readOverride = (path) async =>
        File('${dir.path}/$path').readAsBytes();
    final world = engine.world;
    // A floor, a wall at its back, a block on it.
    world
      ..createEntityWithComponents([
        TransformComponent(position: Vector3(0, 0.25, 2)),
        Cube3DComponent(
          width: 10,
          height: 0.5,
          depth: 12,
          color: const Color(0xFF8A857E),
          roughness: 0.95,
        ),
      ], name: 'Floor')
      ..createEntityWithComponents([
        TransformComponent(position: Vector3(0, -1.5, 6.25)),
        Cube3DComponent(
          width: 10,
          height: 3,
          depth: 0.5,
          color: const Color(0xFFB8B1A6),
          roughness: 0.9,
        ),
      ], name: 'Wall')
      ..createEntityWithComponents([
        TransformComponent(euler: Vector3(-0.9, 0.5, 0)),
        Light3DComponent(kind: Light3DKind.directional, intensity: 3),
      ], name: 'Sun')
      ..createEntityWithComponents([EnvironmentComponent()], name: 'Sky');

    // The editor, with the decals module, on the engine's world; a view
    // from in front and above.
    final scope = EditorScope(
      builtIns: const [BuiltInEditorModule.new],
      world: world,
      modules: [BuiltInDecalsModule(root: dir.path)],
    );
    addTearDown(scope.dispose);
    scope.container.registerSingleton<DecalFileCache>(
      DecalFileCache(root: dir.path),
    );
    scope.sceneState.openScene(
      EditorScene(name: 'level', mode: SceneMode.threeD),
    );
    for (final e in world.entities) {
      scope.sceneState.registerEntity(e);
    }
    final output = OutputCamera(
      viewportSize: const Size(size + 0.0, size + 0.0),
    );
    final editorView = OrbitFlyEditorView.of(output)
      ..viewportSize = const Size(size + 0.0, size + 0.0)
      ..pivot.setValues(0, -0.6, 3.2)
      ..distance = 7
      ..yaw = 0
      ..pitch = -0.5;
    editorView.sync();
    final session = LevelDesignerSession(
      scope: scope,
      uniqueName: scope.entities.uniqueName.call,
      onDuplicate: () {},
      onDelete: () {},
      onArray: (_, _) {},
      readModifiers: () => const ModifierKeys(),
      camera: () => editorView,
    );
    addTearDown(session.dispose);
    session.setTool(DecalStamp3DTool.toolId);
    for (final p in [arrow, scorch, crack]) {
      await DecalFileCache.of(scope).fileOf(p);
    }
    final state = DecalStampState.of(scope);
    void stamp(String path, Vector3 at, {double reach = 0.5}) {
      state
        ..inHand.value = path
        ..reach.value = reach;
      final screen = editorView.projectToScreen(at)!;
      session.onPointerDown(
        Offset.zero,
        32,
        screen: screen,
        canvasSize: const Size(size + 0.0, size + 0.0),
      );
      session.onPointerUp(
        Offset.zero,
        32,
        screen: screen,
        canvasSize: const Size(size + 0.0, size + 0.0),
      );
    }

    // An arrow on the floor, pointing away from the view; a scorch where
    // floor meets wall, wrapping up it; a crack on the wall.
    stamp(arrow, Vector3(-1.6, 0, 3.2));
    stamp(scorch, Vector3(1.4, 0, 5.6), reach: 1.2);
    stamp(crack, Vector3(-0.2, -1.6, 6));
    final stamped = world.entities
        .where((e) => e.hasComponent<Decal3DComponent>())
        .toList();
    expect(stamped, hasLength(3));

    // The engine draws through the editor's own camera.
    final frame = FrameView()
      ..update(output, const Size(size + 0.0, size + 0.0))
      ..isPlanar = false;
    final renderer = service.sceneRenderer..pixelRatio = 1;
    final system = world.systems.whereType<Decals3DSystem>().single;

    Future<Uint8List> draw([
      String name = 'stamped',
      bool boxes = false,
    ]) async {
      // As the editor steps the world while authoring: no time passes.
      for (var i = 0; i < 3; i++) {
        system.update(0);
        renderer.update(frame);
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      renderer.render(canvas, frame);
      expect(await renderer.lastFrame, isTrue);
      if (boxes) {
        // The selection's boxes, as the scene view draws them over it.
        DecalBoxOverlay().paint(
          ViewportOverlayContext(
            canvas: canvas,
            size: const Size(size + 0.0, size + 0.0),
            view: editorView,
            scope: scope,
            isShown: (_) => true,
          ),
        );
      }
      final image = await recorder.endRecording().toImage(size, size);
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      File('build/decal_window/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png.buffer.asUint8List());
      final raw = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!.buffer.asUint8List();
      image.dispose();
      return raw;
    }

    final marked = await draw();
    for (final e in stamped) {
      final laid = e.getComponent<Decal3DComponent>()!.laid;
      expect(laid?.isLaid, isTrue, reason: '${e.name} laid while editing');
    }
    expect(service.decals.meshes, greaterThan(0));
    // Where the arrow lies, the floor is lighter (white paint).
    Offset onScreen(Vector3 p) {
      final s = frame.viewProjection.storage;
      final cx = s[0] * p.x + s[4] * p.y + s[8] * p.z + s[12];
      final cy = s[1] * p.x + s[5] * p.y + s[9] * p.z + s[13];
      final w = s[3] * p.x + s[7] * p.y + s[11] * p.z + s[15];
      return Offset((cx / w + 1) / 2 * size, (cy / w + 1) / 2 * size);
    }

    // The brightest (or darkest) pixel near [at]: a narrow mark is found
    // a few pixels off.
    int bright(Uint8List px, Offset at, {bool darkest = false}) {
      var best = darkest ? 1 << 30 : -1;
      for (var dy = -6; dy <= 6; dy++) {
        for (var dx = -6; dx <= 6; dx++) {
          final x = (at.dx.round() + dx).clamp(0, size - 1);
          final y = (at.dy.round() + dy).clamp(0, size - 1);
          final o = (y * size + x) * 4;
          final v = px[o] + px[o + 1] + px[o + 2];
          best = darkest ? (v < best ? v : best) : (v > best ? v : best);
        }
      }
      return best;
    }

    final arrowAt = onScreen(Vector3(-1.6, 0, 3.2));
    final scorchAt = onScreen(Vector3(1.4, 0, 5.4));
    // Moved away, the decals go with their entities: the floor is bare.
    for (final e in stamped) {
      e.getComponent<TransformComponent>()!.position.x += 40;
    }
    final bareFrame = await draw('stamped_moved_away');
    // ignore: avoid_print
    print(
      'STAMPED arrow ${bright(marked, arrowAt)} vs ${bright(bareFrame, arrowAt)}, '
      'scorch ${bright(marked, scorchAt, darkest: true)} vs '
      '${bright(bareFrame, scorchAt, darkest: true)}',
    );
    expect(
      bright(marked, arrowAt),
      greaterThan(bright(bareFrame, arrowAt) + 40),
    );
    expect(
      bright(marked, scorchAt, darkest: true),
      lessThan(bright(bareFrame, scorchAt, darkest: true) - 40),
    );
    // Put back for the saved picture; then with them selected, their boxes
    // drawn.
    for (final e in stamped) {
      e.getComponent<TransformComponent>()!.position.x -= 40;
    }
    await draw();
    scope.sceneState.clearMultiSelection();
    for (final e in stamped) {
      scope.sceneState.toggleMultiSelect(e);
    }
    final boxed = await draw('stamped_selected', true);
    var lines = 0;
    for (var o = 0; o < boxed.length; o += 4) {
      // The boxes' colour (0x7FD4C1), and nothing like it in the scene.
      if (boxed[o] < 160 && boxed[o + 1] > 180 && boxed[o + 2] > 160) lines++;
    }
    expect(lines, greaterThan(200), reason: 'the boxes drawn');
  }, skip: skip);
}
