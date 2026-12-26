// The look of a 3-D level, edited: the day's strip, the weathers, lamp
// colours and picture looks; a light's and an area's handles; what the Add
// menu places; and the weather shown in a level that isn't running.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine_editor/just_game_engine_editor.dart';
import 'package:just_game_engine_editor/src/graphics/graphics.dart';
import 'package:just_game_engine_editor/src/inspector/entity_inspector_panel.dart';

import '../support/test_scope.dart';

void main() {
  late EditorScope scope;

  setUp(() {
    final world = World()..initialize();
    Graphics3D.registerDefinitions(world.context);
    scope = testScope(world: world, modules: [BuiltInGraphics3DModule()]);
    scope.sceneState.sceneMode.value = SceneMode.threeD;
  });

  Entity add(String name, List<Component> components, {Vector3? at}) =>
      scope.world.createEntityWithComponents([
        TransformComponent(position: at),
        ...components,
      ], name: name);

  Future<void> show(WidgetTester tester, Entity entity) async {
    scope.sceneState.selectEntity(entity);
    tester.view
      ..physicalSize = const Size(420, 3000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      EditorScopeProvider(
        scope: scope,
        child: MaterialApp(
          home: Scaffold(
            body: EntityInspectorPanel(
              sceneState: scope.sceneState,
              world: scope.world,
              scope: scope,
              onGroupSelection: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('the day is dragged along its strip, one undo step', (
    tester,
  ) async {
    final time = TimeOfDayComponent(hour: 10);
    await show(tester, add('Sky', [time]));
    final strip = tester.getRect(
      find.descendant(
        of: find.byType(DayStrip),
        matching: find.bySemanticsLabel('Time of day'),
      ),
    );
    Offset at(double hour) =>
        Offset(strip.left + strip.width * hour / 24, strip.center.dy);
    final drag = await tester.startGesture(at(10));
    for (final hour in [13.0, 16.0, 20.0]) {
      await drag.moveTo(at(hour));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await drag.up();
    await tester.pump(const Duration(seconds: 1));
    expect(time.hour, closeTo(20, 0.1));
    expect(scope.history.undoDepth, 1);
    scope.history.undo();
    expect(time.hour, 10);

    await tester.tap(find.text('Sunset'));
    await tester.pump(const Duration(seconds: 1));
    final up = Vector3.zero();
    time.sunInto(up);
    expect(up.y, closeTo(0, 1e-3), reason: 'on the horizon');
  });

  testWidgets('a weather is pressed, and shown at once though nothing runs', (
    tester,
  ) async {
    final weather = WeatherComponent();
    final sky = add('Sky', [weather]);
    await show(tester, sky);
    await tester.tap(find.text('Storm'));
    await tester.pump(const Duration(seconds: 1));
    expect(weather.kind, WeatherKind.storm);
    final outdoors = Outdoors3D()..showAtRest(scope.world, 1 / 60);
    expect(outdoors.weather.lightning, greaterThan(0));
    scope.history.undo();
    outdoors.showAtRest(scope.world, 1 / 60);
    expect(outdoors.weather.lightning, 0);
  });

  testWidgets('a lamp\'s colour is pressed', (tester) async {
    final light = Light3DComponent();
    await show(tester, add('Lamp', [light]));
    await tester.tap(find.bySemanticsLabel('Candle'));
    await tester.pump(const Duration(seconds: 1));
    expect(light.color, LightColour.ofKelvin(1900));
    expect(light.color.r, greaterThan(light.color.b));
    // White about where the sun is; bluer beyond.
    final noon = LightColour.ofKelvin(6600);
    expect(noon.r, closeTo(1, 0.01));
    expect(noon.b, closeTo(1, 0.02));
    expect(LightColour.ofKelvin(12000).r, lessThan(0.8));
  });

  testWidgets('a look is one step, and leaves the exposure and focus', (
    tester,
  ) async {
    final volume = PostProcessVolumeComponent(
      setsExposure: true,
      exposure: 1.5,
      setsColors: true,
      tint: 0.7,
    );
    await show(tester, add('Volume', [volume]));
    await tester.tap(find.text('Noir'));
    await tester.pump(const Duration(seconds: 1));
    expect(volume.saturation, 0);
    expect(volume.tint, 0, reason: 'the last look\'s is gone');
    expect(volume.setsLens, isTrue);
    expect(volume.exposure, 1.5);
    expect(scope.history.undoDepth, 1);
    expect(scope.history.nextUndoLabel.value, 'Look: Noir');
    scope.history.undo();
    expect((volume.saturation, volume.tint, volume.setsLens), (1, 0.7, false));
  });

  testWidgets('it says what another entity of the level takes over', (
    tester,
  ) async {
    final sun = add('Old sun', [
      Light3DComponent(kind: Light3DKind.directional),
    ]);
    expect(LookContributions.notesOn(sun, scope.world), isEmpty);
    final first = add('Clock', [TimeOfDayComponent()]);
    final second = add('Clock 2', [TimeOfDayComponent()]);
    expect(LookContributions.notesOn(first, scope.world), isEmpty);
    expect(
      LookContributions.notesOn(second, scope.world).single,
      contains('Clock has the level\'s time of day'),
    );
    await show(tester, sun);
    expect(find.textContaining('the sun is that of Clock'), findsOneWidget);
  });

  group('handles', () {
    ViewportHandle at(List<ViewportHandle> handles, String tip) =>
        handles.singleWhere((h) => h.tooltip!.contains(tip));

    // A pointer over [target], seen from far off along +Z and a bit above.
    HandleDrag over(Vector3 target, ViewportHandle handle) {
      final eye = Vector3(target.x + 3, target.y - 20, target.z - 30);
      return HandleDrag(
        ray: Ray3D.originDirection(eye, (target - eye)..normalize()),
        start: handle.position,
        snap: false,
        grid: 1,
      );
    }

    test('a point light\'s range follows the pointer', () {
      final light = Light3DComponent(range: 4);
      final lamp = add('Lamp', [light], at: Vector3(1, -2, 3));
      final handle = Light3DHandles().handlesOf(lamp, scope).single;
      expect(handle.position.x, closeTo(5, 1e-9));
      handle.onDrag(over(Vector3(8, -2, 3), handle));
      expect(light.range, closeTo(7, 1e-6));
    });

    test('a spot\'s cone opens and shuts; the inner never past the outer', () {
      final light = Light3DComponent(
        kind: Light3DKind.spot,
        range: 10,
        innerConeAngle: 0.3,
        outerConeAngle: 0.5,
      );
      final lamp = add('Spot', [light], at: Vector3(0, -5, 0));
      final wide = at(Light3DHandles().handlesOf(lamp, scope), 'how wide');
      expect(wide.position.z, closeTo(10, 1e-9));
      expect(wide.position.x, closeTo(10 * math.tan(0.5), 1e-9));
      wide.onDrag(over(Vector3(10, -5, 10), wide));
      expect(light.outerConeAngle, closeTo(math.pi / 4, 1e-6));
      wide.onDrag(over(Vector3(1, -5, 10), wide));
      expect(light.outerConeAngle, closeTo(math.atan(0.1), 1e-6));
      expect(light.innerConeAngle, light.outerConeAngle);
      final sun = add('Sun', [Light3DComponent(kind: Light3DKind.directional)]);
      expect(Light3DHandles().handlesOf(sun, scope), isEmpty);
    });

    test('a volume\'s side is pulled, the one opposite stays', () {
      final volume = PostProcessVolumeComponent(
        everywhere: false,
        size: Vector3(4, 2, 6),
      );
      final entity = add('Volume', [volume], at: Vector3(10, -1, 0));
      final handles = Area3DHandles().handlesOf(entity, scope);
      expect(handles.length, 6);
      final right = handles.reduce(
        (a, b) => a.position.x > b.position.x ? a : b,
      );
      right.onDrag(over(Vector3(15, -1, 0), right));
      expect(volume.size.x, closeTo(7, 1e-6));
      expect(volume.size.z, 6);
      final p = entity.getComponent<TransformComponent>()!.position;
      expect(p.x - volume.size.x / 2, closeTo(8, 1e-6), reason: 'left side');
      volume.everywhere = true;
      expect(Area3DHandles().handlesOf(entity, scope), isEmpty);
    });

    test('a lake has four sides, a sea none', () {
      final lake = Water3DComponent(width: 10, depth: 4);
      final entity = add('Lake', [lake]);
      expect(Area3DHandles().handlesOf(entity, scope).length, 4);
      lake.width = 0;
      expect(Area3DHandles().handlesOf(entity, scope), isEmpty);
    });
  });

  test('every entry of the Add menu builds, faces and is saved', () {
    final surface = SurfacePoint(Vector3(1, -2, 3), Vector3(0, -1, 0));
    for (final prefab in LookPrefabs.all) {
      final made = prefab.buildAt!(surface);
      for (final component in made) {
        expect(
          scope.definitions.definitionFor(component),
          isNotNull,
          reason: '${prefab.name}: ${component.runtimeType}',
        );
      }
      final place = made.first as TransformComponent;
      expect(place.position.y, lessThanOrEqualTo(-2), reason: prefab.name);
      if (prefab.id == 'look.spot' || prefab.id == 'look.sun') {
        final turn = Quaternion.identity(), ahead = Vector3(0, 0, 1);
        place.rotationInto(turn);
        turn.rotate(ahead);
        expect(ahead.y, greaterThan(0.5), reason: '${prefab.name} shines down');
      }
      expect(scope.prefabs.byId(prefab.id), isNotNull);
    }
  });
}
