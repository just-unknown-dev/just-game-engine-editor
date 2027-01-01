// The inspector with several entities selected: what they share, edited on
// all of them as one undo step.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine_editor/just_game_engine_editor.dart';
import 'package:just_game_engine_editor/src/inspector/entity_inspector_panel.dart';

import '../support/test_scope.dart';

void main() {
  late EditorScope scope;

  setUp(() {
    final world = World()..initialize();
    Graphics3D.registerDefinitions(world.context);
    scope = testScope(world: world);
  });

  Entity node(String name, double x, double y, [List<Component>? more]) =>
      scope.world.createEntityWithComponents([
        TransformComponent()..position.setValues(x, y, 0),
        ...?more,
      ], name: name);

  Future<void> show(WidgetTester tester, List<Entity> entities) async {
    scope.sceneState.selectEntity(entities.first);
    for (final other in entities.skip(1)) {
      scope.sceneState.toggleMultiSelect(other);
    }
    tester.view
      ..physicalSize = const Size(420, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
    await tester.pump(const Duration(seconds: 1));
  }

  Finder cell(double value) => find
      .byWidgetPredicate(
        (w) =>
            w is TextField &&
            double.tryParse(w.controller?.text ?? '') == value,
      )
      .first;

  Future<void> type(WidgetTester tester, double over, String text) async {
    await tester.enterText(cell(over), text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(seconds: 1));
  }

  Vector3 at(Entity e) => e.getComponent<TransformComponent>()!.position;
  List<double> xs(List<Entity> of) => [for (final e in of) at(e).x];
  List<double> ys(List<Entity> of) => [for (final e in of) at(e).y];

  testWidgets('a new X is given to all; each keeps its own Y; one undo', (
    tester,
  ) async {
    final all = [node('A', 11, 40), node('B', 12, 50), node('C', 13, 60)];
    await show(tester, all);
    expect(find.text('3 entities selected'), findsOneWidget);
    // The first of the selection's are shown.
    final shown = scope.sceneState.selectedEntities.first;

    await type(tester, at(shown).x, '7');

    expect(xs(all), [7, 7, 7]);
    expect(ys(all), [40, 50, 60]);
    expect(scope.history.undoDepth, 1);
    expect(scope.history.nextUndoLabel.value, 'Change Position of 3 entities');
    scope.history.undo();
    expect(xs(all), [11, 12, 13]);
    expect(ys(all), [40, 50, 60]);
    scope.history.redo();
    expect(xs(all), [7, 7, 7]);
  });

  testWidgets('dragging a number is one step for all of them', (tester) async {
    final all = [node('A', 11, 40), node('B', 12, 50)];
    await show(tester, all);
    final x = at(scope.sceneState.selectedEntities.first).x;

    // Two values of one drag, then another edit after a press.
    await type(tester, x, '20');
    await type(tester, 20, '30');
    expect(xs(all), [30, 30]);
    expect(scope.history.undoDepth, 1);
    scope.history.breakMerge();
    await type(tester, 30, '35');
    expect(scope.history.undoDepth, 2);
    scope.history
      ..undo()
      ..undo();
    expect(xs(all), [11, 12]);
  });

  testWidgets('lights: a setting they share, one they differ in', (
    tester,
  ) async {
    final lights = [
      Light3DComponent(intensity: 21, range: 8),
      Light3DComponent(intensity: 21, range: 9),
    ];
    final all = [
      for (final (i, light) in lights.indexed) node('L$i', 0, 0, [light]),
    ];
    await show(tester, all);
    expect(find.byIcon(Icons.call_split_rounded), findsOneWidget);

    await type(tester, 21, '33');
    expect([for (final l in lights) l.intensity], [33, 33]);
    expect([for (final l in lights) l.range], [8, 9]);

    await tester.tap(find.byIcon(Icons.call_split_rounded));
    await tester.pump(const Duration(seconds: 1));
    expect(lights[0].range, lights[1].range);
    expect(find.byIcon(Icons.call_split_rounded), findsNothing);
  });

  testWidgets('turned off and on together, those already so left alone', (
    tester,
  ) async {
    final all = [node('A', 0, 0), node('B', 0, 0)];
    all[1].isActive = false;
    await show(tester, all);

    await tester.tap(find.byIcon(Icons.indeterminate_check_box_rounded));
    await tester.pump(const Duration(seconds: 1));
    expect([for (final e in all) e.isActive], [true, true]);
    await tester.tap(find.byIcon(Icons.check_box_rounded).first);
    await tester.pump(const Duration(seconds: 1));
    expect([for (final e in all) e.isActive], [false, false]);
    scope.history
      ..undo()
      ..undo();
    expect([for (final e in all) e.isActive], [true, false]);
  });

  testWidgets('a preview shows on all, and is put back on all', (tester) async {
    final all = [
      node('A', 0, 0, [Light3DComponent(color: const Color(0xFF112233))]),
      node('B', 0, 0, [Light3DComponent(color: const Color(0xFF445566))]),
    ];
    final light = scope.definitions.definitionFor(
      all[0].getComponent<Light3DComponent>()!,
    )!;
    List<int> colours() => [
      for (final e in all) e.getComponent<Light3DComponent>()!.color.toARGB32(),
    ];
    final before = colours();
    LivePreview? preview;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DefinitionSection(
              entity: all[0],
              component: all[0].getComponent<Light3DComponent>()!,
              others: [
                (
                  entity: all[1],
                  component: all[1].getComponent<Light3DComponent>()!,
                ),
              ],
              definition: light,
              scope: scope
                ..fieldEditors.register('color', (c) {
                  preview = c.preview;
                  return const SizedBox();
                }, override: true),
              onDelete: () {},
              onChanged: () {},
            ),
          ),
        ),
      ),
    );
    preview!.show(const Color(0xFFABCDEF));
    expect(colours(), [0xFFABCDEF, 0xFFABCDEF]);
    preview!.restore();
    expect(colours(), before);
    expect(scope.history.undoDepth, 0);
  });
}
