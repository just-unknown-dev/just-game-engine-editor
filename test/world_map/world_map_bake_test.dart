// A 2-D level's map: drawn through the game's camera for a moment, which is
// then where it was. And Bake Map on the component's card.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Transform;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine_editor/just_game_engine_editor.dart';
import 'package:just_game_engine_editor/src/inspector/entity_inspector_panel.dart';
import 'package:just_game_engine_editor/src/plugin/plugin.dart';
import 'package:just_game_engine_editor/src/world_map/world_map.dart';

import '../support/real_io.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Engine engine;
  late EditorScope scope;

  setUp(() => dir = Directory.systemTemp.createTempSync('jge_map'));
  tearDown(() => deleteWhenFree(dir));

  Future<void> start() async {
    engine = Engine();
    await engine.initialize();
    registerDefaultSystems(engine.world, engine);
    engine.world.sceneMode = SceneMode.twoD;
    scope = EditorScope(
      builtIns: const [BuiltInEditorModule.new],
      engine: engine,
      projectRoot: dir.path,
    );
  }

  void box(double x, double y, Color color, {List<Component> also = const []}) {
    engine.world.createEntityWithComponents([
      TransformComponent(position: Vector3(x, y, 0)),
      Rectangle2DComponent(
        width: 100,
        height: 100,
        strokeWidth: 0,
        fillStyle: ShapePaintStyle(color: color),
      ),
      ...also,
    ]);
  }

  testWidgets('a 2-D level is pictured, and the camera is where it was', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await start();
      box(50, 50, const Color(0xFFFF0000));
      box(1950, 950, const Color(0xFF00FF00));
      box(
        900,
        500,
        const Color(0xFFFFFF00),
        also: [CharacterBody2DComponent()],
      );
      final camera = engine.camera.mainCamera
        ..position = const Offset(7, 8)
        ..zoom = 2;
      final level = WorldMapComponent();
      final said = await WorldMapContributions.bake(scope, level);
      expect(said, startsWith('Map baked: 2 tiles, 2048 by 1024'));
      expect((camera.position, camera.zoom), (const Offset(7, 8), 2));
      final file = WorldMapFile.parse(
        File('${dir.path}/${level.map}').readAsStringSync(),
      );
      expect((file.left, file.top), (-24, -12));
      expect(file.missing, hasLength(6));
      final codec = await ui.instantiateImageCodec(
        File('${dir.path}/${file.tilePath(0, 0)}').readAsBytesSync(),
      );
      final image = (await codec.getNextFrame()).image;
      final raw = (await image.toByteData())!;
      int pixel(int x, int y) => raw.getUint32((y * 512 + x) * 4);
      expect(pixel(24 + 50, 12 + 50), 0xFF0000FF);
      expect(pixel(24 + 150, 12 + 50), 0, reason: 'nothing there');

      // Nothing to show.
      engine.world
        ..destroyAllEntities()
        ..sceneMode = SceneMode.twoD;
      expect(
        await WorldMapContributions.bake(scope, WorldMapComponent()),
        contains('nothing in the level'),
      );
      expect(WorldMapBaker.progress.value, isNull);
      scope.dispose();
      engine.dispose();
    });
  });

  testWidgets("Bake Map is on the component's card", (tester) async {
    await tester.runAsync(start);
    box(50, 50, const Color(0xFFFF0000));
    final level = WorldMapComponent();
    final entity = engine.world.createEntityWithComponents([level]);
    await tester.binding.setSurfaceSize(const Size(500, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    scope.sceneState.selectedEntity.value = entity;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorScopeProvider(
            scope: scope,
            child: EntityInspectorPanel(
              scope: scope,
              sceneState: scope.sceneState,
              world: scope.world,
              onGroupSelection: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Bake Map'));
    await pumpUntil(tester, () => level.map.isNotEmpty, what: 'the map');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('level.worldmap.json'), findsWidgets);
    expect(find.textContaining('Map baked: 1 tile'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    scope.dispose();
    engine.dispose();
  });
}
