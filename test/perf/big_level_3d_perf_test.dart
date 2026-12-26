// What the editor does with a big 3-D level that costs per entity if it is
// not kept: finding what is under the pointer (on every move of the mouse),
// where something placed goes, what a rectangle takes in, and the rows of
// the scene tree.
//
// Skipped in a plain run (dart_test.yaml); run with:
//   flutter test --tags perf --run-skipped test/perf/big_level_3d_perf_test.dart
@Tags(['perf'])
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

import 'package:just_game_engine_editor/src/inspector/entity_inspector_panel.dart';

import '../support/test_scope.dart';

/// How many entities: a small town, and a city.
const _sizes = [10000, 50000];

void main() {
  for (final n in _sizes) {
    test('$n entities: picking and the scene tree', () {
      final world = World(extensions: [BuiltInComponents.extension])
        ..initialize();
      addTearDown(world.dispose);
      final roots = <EntityId>[];
      final random = math.Random(1);
      final side = math.sqrt(n) * 6;
      Entity? group;
      for (var i = 0; i < n; i++) {
        final e = world.createEntityWithComponents([
          TransformComponent(
            position: Vector3(
              (random.nextDouble() - 0.5) * side,
              -1,
              random.nextDouble() * side,
            ),
          ),
          if (i % 50 != 0) Cube3DComponent(),
        ], name: 'E$i');
        if (i % 50 == 0) {
          group = e;
          roots.add(e.id);
        } else {
          e.addComponent(ParentComponent(parentId: group!.id));
          (group.getComponent<ChildrenComponent>() ??
                  (group..addComponent(ChildrenComponent()))
                      .getComponent<ChildrenComponent>()!)
              .addChild(e.id);
        }
      }
      final camera = OutputCamera()..viewportSize = const Size(1600, 900);
      final view = OrbitFlyEditorView.of(camera)
        ..pivot.setValues(0, 0, 40)
        ..distance = 60;
      view.sync();
      final all = world.entities.toList();
      late final LevelDesignerController session;
      final picker = RayEntityPicker(
        where: (e) => e.isActive && session.isPickable(e),
      );
      final scope = testScope(world: world);
      session = LevelDesignerController(
        sceneState: scope.sceneState,
        history: scope.history,
        view: scope.view,
        tools: ToolRegistry(),
        prefabs: scope.prefabs,
      );
      scope.view.toggleLocked(roots.last);

      String time(String what, int times, void Function(int i) run) {
        run(0); // the first time by itself
        final first = Stopwatch()..start();
        run(1);
        first.stop();
        final clock = Stopwatch()..start();
        for (var i = 0; i < times; i++) {
          run(i);
        }
        return '$what ${(clock.elapsedMicroseconds / times / 1000).toStringAsFixed(3)} ms';
      }

      final index = SceneTreeIndex();
      final lines = [
        time(
          'a pick',
          40,
          (i) => picker.pickAt(view, Offset(400 + i * 20, 500), all),
        ),
        time(
          'a place',
          40,
          (i) => picker.placementAt(view, Offset(400 + i * 20, 500), all),
        ),
        time(
          'a rectangle',
          20,
          (i) => picker.pickInRect(
            view,
            Rect.fromLTWH(300, 300, 200.0 + i, 200),
            all,
          ),
        ),
        time(
          'the tree, shut',
          20,
          (_) => SceneTreeModel.build(
            world: world,
            rootOrder: roots,
            expanded: const {},
          ),
        ),
        time(
          'the tree, open',
          10,
          (_) => SceneTreeModel.build(
            world: world,
            rootOrder: roots,
            expanded: roots.toSet(),
          ),
        ),
        time(
          'a row opened',
          20,
          (i) => SceneTreeModel.build(
            world: world,
            rootOrder: roots,
            expanded: {roots[i]},
            index: index,
          ),
        ),
        time(
          'a search',
          10,
          (i) => SceneTreeModel.build(
            world: world,
            rootOrder: roots,
            expanded: const {},
            filter: TreeFilter(text: 'e1$i'),
            index: index,
          ),
        ),
      ];
      // ignore: avoid_print
      print('$n entities: ${lines.join(', ')}');
    });
  }

  test('a ray against a big model', () {
    // A round thing of 200,000 triangles.
    const rings = 250, round = 400;
    final positions = Float32List((rings + 1) * (round + 1) * 3);
    var at = 0;
    for (var r = 0; r <= rings; r++) {
      final a = math.pi * r / rings;
      for (var i = 0; i <= round; i++) {
        final b = math.pi * 2 * i / round;
        positions[at++] = math.sin(a) * math.cos(b);
        positions[at++] = math.cos(a);
        positions[at++] = math.sin(a) * math.sin(b);
      }
    }
    final indices = <int>[
      for (var r = 0; r < rings; r++)
        for (var i = 0; i < round; i++) ...[
          r * (round + 1) + i,
          r * (round + 1) + i + 1,
          (r + 1) * (round + 1) + i,
          r * (round + 1) + i + 1,
          (r + 1) * (round + 1) + i + 1,
          (r + 1) * (round + 1) + i,
        ],
    ];
    final model = ModelGeometry(positions, Uint32List.fromList(indices));
    double ray(int i) => RayTriangles.nearestHit(
      model,
      Vector3(0.3 - i * 0.001, 0.2, -5),
      Vector3(0, 0, 1),
    )!;
    var clock = Stopwatch()..start();
    ray(0);
    final first = clock.elapsedMicroseconds / 1000;
    clock = Stopwatch()..start();
    for (var i = 1; i <= 200; i++) {
      ray(i);
    }
    // ignore: avoid_print
    print(
      '${model.triangleCount} triangles: the first ray $first ms, then '
      '${clock.elapsedMicroseconds / 200 / 1000} ms',
    );
  });

  for (final n in [10, 1000, 10000]) {
    testWidgets('$n entities selected: the inspector', (tester) async {
      final scope = testScope();
      for (var i = 0; i < n; i++) {
        final e = scope.world.createEntityWithComponents([
          TransformComponent(position: Vector3(i.toDouble(), 0, 0)),
          VelocityComponent(),
          LayerComponent(),
          HealthComponent(maxHealth: 10),
        ], name: 'E$i');
        i == 0
            ? scope.sceneState.selectEntity(e)
            : scope.sceneState.toggleMultiSelect(e);
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EntityInspectorPanel(
              sceneState: scope.sceneState,
              world: scope.world,
              scope: scope,
              onGroupSelection: () {},
            ),
          ),
        ),
      );
      final clock = Stopwatch()..start();
      const times = 10;
      for (var i = 0; i < times; i++) {
        scope.sceneState.refresh();
        await tester.pump(const Duration(seconds: 1));
      }
      // ignore: avoid_print
      print(
        '$n entities: selected together, a frame of the inspector '
        '${(clock.elapsedMicroseconds / times / 1000).toStringAsFixed(1)} ms',
      );
    });
  }
}
