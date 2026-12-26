@Tags(['gpu'])
library;

// A 3-D level's map, its picture taken on a real GPU: what is where, what is
// left out, and the way round it is.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Transform;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine_editor/just_game_engine_editor.dart';
import 'package:just_game_engine_editor/src/world_map/world_map.dart';
import 'package:just_graphics_engine/testing.dart';

import '../support/real_io.dart';

Future<ui.Image> _read(String path) async {
  final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
  return (await codec.getNextFrame()).image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final skip = gpuUnavailableReason();
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('jge_map'));
  tearDown(() => deleteWhenFree(dir));

  testWidgets('a level is pictured from above, cut into tiles', (tester) async {
    await tester.runAsync(() async {
      File('${dir.path}/pubspec.yaml').writeAsStringSync(
        'name: g\nflutter:\n  assets:\n    - assets/scenes/\n',
      );
      final engine = Engine(config: EngineConfig(services: [Graphics3D()]));
      await engine.initialize();
      final world = engine.world..sceneMode = SceneMode.threeD;
      final scope = EditorScope(engine: engine, projectRoot: dir.path);
      void box(
        double x,
        double z,
        Color color, {
        double size = 20,
        double y = 0,
        List<Component> also = const [],
      }) => world.createEntityWithComponents([
        TransformComponent(position: Vector3(x, y, z)),
        Cube3DComponent(
          width: size,
          depth: size,
          height: 2,
          color: color,
          unlit: true,
        ),
        ...also,
      ]);

      const red = Color(0xFFFF0000), green = Color(0xFF00FF00);
      const blue = Color(0xFF0000FF), yellow = Color(0xFFFFFF00);
      // Red in the south-west, green to the east of it, blue to the north.
      box(10, 10, red);
      box(990, 10, green);
      box(10, 990, blue);
      // Left out: a crate that falls, and what is told to be.
      box(500, 500, yellow, also: [RigidBody3DComponent()]);
      box(500, 300, yellow, also: [TagComponent(WorldMapComponent.offMapTag)]);
      // A roof over the red one.
      box(10, 10, yellow, y: -20);
      final level = WorldMapComponent(ceiling: 10, detail: 1);
      world.createEntityWithComponents([level]);

      final said = await WorldMapContributions.bake(scope, level);
      expect(said, startsWith('Map baked: 3 tiles'), reason: said);
      expect(level.map, 'assets/maps/level.worldmap.json');
      final file = WorldMapFile.parse(
        File('${dir.path}/${level.map}').readAsStringSync(),
      );
      expect((file.columns, file.rows, file.tileSize), (2, 2, 512));
      expect(file.missing, ['1_0']);
      expect(File('${dir.path}/assets/maps/level_1_0.png').existsSync(), false);
      expect(
        File('${dir.path}/pubspec.yaml').readAsStringSync(),
        contains('    - assets/maps/\n'),
      );

      // Where a place is on the picture, by the file's own measures.
      final space = MapSpace(world);
      Future<List<int>> at(double x, double z) async {
        final place = space.toMap(Vector3(x, 0, z));
        final column = (place.dx - file.left) ~/ file.tileSize;
        final row = (place.dy - file.top) ~/ file.tileSize;
        final image = await _read('${dir.path}/${file.tilePath(column, row)!}');
        final pixels = await readPixels(image);
        final color = pixels.atFraction(
          (place.dx - file.left) / file.tileSize - column,
          (place.dy - file.top) / file.tileSize - row,
        );
        return [color[0], color[1], color[2]];
      }

      List<Matcher> near(int r, int g, int b) => [
        for (final v in [r, g, b]) v > 128 ? greaterThan(120) : lessThan(90),
      ];
      expect(await at(10, 10), near(255, 0, 0), reason: 'under the roof');
      expect(await at(990, 10), near(0, 255, 0));
      expect(await at(10, 990), near(0, 0, 255));
      final nothing = await at(500, 200);
      expect(await at(490, 498), nothing, reason: 'the crate is left out');

      final all = await _read('${dir.path}/${file.overview}');
      expect((all.width, all.height), (1024, 1024));

      // A smaller part next time: the tiles that are no more go.
      level
        ..centerX = 10
        ..centerY = 990
        ..width = 100
        ..height = 100;
      expect(
        await WorldMapContributions.bake(scope, level),
        startsWith('Map baked: 1 tile,'),
      );
      expect(
        [
          for (final f in Directory('${dir.path}/assets/maps').listSync())
            f.uri.pathSegments.last,
        ]..sort(),
        ['level.worldmap.json', 'level_0_0.png', 'level_all.png'],
      );
      expect(WorldMapBaker.progress.value, isNull);

      // The renderer is as it was.
      expect(engine.graphics3D!.sceneRenderer.aids, isNull);
      scope.dispose();
      engine.dispose();
    });
  }, skip: skip != null);

  testWidgets('a shiny floor is as light all over', (tester) async {
    await tester.runAsync(() async {
      File('${dir.path}/pubspec.yaml').writeAsStringSync('name: g\n');
      final engine = Engine(config: EngineConfig(services: [Graphics3D()]));
      await engine.initialize();
      final world = engine.world..sceneMode = SceneMode.threeD;
      final scope = EditorScope(engine: engine, projectRoot: dir.path);
      world
        ..createEntityWithComponents([
          TransformComponent(),
          TimeOfDayComponent(hour: 10, sunIntensity: 3),
        ])
        ..createEntityWithComponents([
          TransformComponent(),
          Cube3DComponent(
            width: 600,
            depth: 600,
            height: 1,
            color: const Color(0xFF808080),
            roughness: 0.3,
          ),
        ]);
      final level = WorldMapComponent(detail: 1);
      world.createEntityWithComponents([level]);
      final said = await WorldMapContributions.bake(scope, level);
      expect(said, startsWith('Map baked: 4 tiles'), reason: said);
      final pixels = await readPixels(
        await _read('${dir.path}/assets/maps/level_all.png'),
      );
      final light = [
        for (final x in const [0.25, 0.35, 0.49, 0.51, 0.65, 0.75])
          for (final y in const [0.25, 0.35, 0.49, 0.51, 0.65, 0.75])
            pixels.atFraction(x, y)[1],
      ]..sort();
      expect(light.first, greaterThan(20));
      expect(light.last - light.first, lessThan(4), reason: '$light');
      scope.dispose();
      engine.dispose();
    });
  }, skip: skip != null);
}
