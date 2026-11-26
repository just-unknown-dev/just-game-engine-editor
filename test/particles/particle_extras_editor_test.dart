// The particle window's extras: a Trail card turns a trail on and off and
// edits it; the Render card draws particles as meshes (a built-in one
// picked) or quads, with a softness; the Collision card offers the world;
// a reset card takes them back to none. The preview runs them: its trails
// are drawn (a draw of their own), and particles colliding with the world
// stop at the grid.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine_editor/src/particles/particles.dart';
import 'package:just_graphics_engine/renderer.dart' show kParticleFloats;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the cards', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('jge_particle_extras');
      addTearDown(() => dir.deleteSync(recursive: true));
    });

    Future<ParticleEffectWorkspaceState> open(WidgetTester tester) async {
      File(
        '${dir.path}/a.particles.json',
      ).writeAsStringSync(ParticlePreset.starter.encode());
      tester.view.physicalSize = const Size(1500, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final scope = EditorScope(
        world: World()..initialize(),
        modules: const [],
      );
      addTearDown(scope.dispose);
      final key = GlobalKey<ParticleEffectWorkspaceState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ParticleEffectWorkspace(
              key: key,
              path: 'a.particles.json',
              root: dir.path,
              workspace: WorkspaceContext(
                scope: scope,
                onClose: () {},
                path: 'a.particles.json',
              ),
              loadOnStart: false,
            ),
          ),
        ),
      );
      final state = key.currentState!;
      await tester.runAsync(state.load);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      return state;
    }

    Finder cards() => find
        .descendant(
          of: find.byKey(const ValueKey('cards:0')),
          matching: find.byType(Scrollable),
        )
        .first;

    Future<void> reveal(WidgetTester tester, Finder target) async {
      await tester.scrollUntilVisible(target, 120, scrollable: cards());
      await tester.pump();
    }

    Future<void> tapText(
      WidgetTester tester,
      Finder within,
      String text,
    ) async {
      final f = find.descendant(of: within, matching: find.text(text));
      await reveal(tester, f);
      await tester.tap(f.first);
      await tester.pump(const Duration(milliseconds: 16));
    }

    testWidgets('a trail turned on, edited, and off again', (tester) async {
      final state = await open(tester);
      final toggle = find.byKey(const ValueKey('trail:on'));
      await reveal(tester, toggle);
      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 16));
      expect(state.effect.emitters.single.trail, const ParticleTrailSpec());
      expect(find.byKey(const ValueKey('whole:Points:16')), findsOneWidget);
      // The preview takes it at once.
      expect(state.previewSimulation.file.emitters.single.trail, isNotNull);
      state.changeEmitter(
        (e) => e.copyWith(trail: e.trail!.copyWith(lifetime: 0.5)),
        label: 'Lasts',
      );
      await tester.pump(const Duration(milliseconds: 16));
      expect(state.effect.emitters.single.trail!.lifetime, 0.5);
      // The card's reset takes it away.
      final card = find.byKey(const ValueKey('card:trail'));
      await tester.tap(
        find.descendant(of: card, matching: find.byIcon(Icons.restart_alt)),
      );
      await tester.pump(const Duration(milliseconds: 16));
      expect(state.effect.emitters.single.trail, isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('meshes: drawn as a built-in one, then quads again', (
      tester,
    ) async {
      final state = await open(tester);
      final drawnAs = find.byKey(const ValueKey('render:mesh'));
      await tapText(tester, drawnAs, 'Meshes');
      expect(
        state.effect.emitters.single.render.mesh,
        const ParticleMeshSpec(),
      );
      await tapText(
        tester,
        find.byKey(const ValueKey('mesh:builtIn')),
        'Casing',
      );
      expect(state.effect.emitters.single.render.mesh!.mesh, 'casing');
      expect(find.byKey(const ValueKey('toggle:Shadows')), findsOneWidget);
      // No sprite or blend for a mesh.
      expect(find.byKey(const ValueKey('choice:Blend')), findsNothing);
      await tapText(tester, drawnAs, 'Quads');
      expect(state.effect.emitters.single.render.mesh, isNull);
      expect(find.byKey(const ValueKey('slider:Softness')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the world to collide with, and what it costs', (tester) async {
      final state = await open(tester);
      await tapText(
        tester,
        find.byKey(const ValueKey('choice:Bounces off')),
        'World',
      );
      final c = state.effect.emitters.single.collision;
      expect(c.mode, ParticleCollisionMode.world);
      expect(find.textContaining('rays are cast'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('collision:layers:65535')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('the preview', () {
    Render3DView view() {
      final v = Render3DView()
        ..width = 64
        ..height = 64
        ..lookAt(Vector3(0, -1, -6), Vector3.zero());
      v.projection.setPerspectiveYDown(1, 1, 0.05, 200);
      return v;
    }

    test('a trail is drawn, a call of its own', () {
      final sim = ParticlePreview(path: 'a.particles.json')
        ..show(ParticlePreset.tracer.file);
      addTearDown(sim.dispose);
      sim.seek(0.04);
      final scene = Render3DScene();
      sim.write(scene, view());
      expect(scene.ribbons.single.vertexCount, greaterThan(0));
      expect(ParticlePreview.drawsIn(scene), 2);
    });

    test('particles colliding with the world stop at the grid', () {
      const falling = ParticleEffectFile(
        emitters: [
          ParticleEmitterSpec(
            duration: 0.1,
            bursts: [ParticleBurst(count: ParticleRange(20))],
            shape: ParticleShapeSpec(kind: ParticleShapeKind.sphere),
            lifetime: ParticleRange(3),
            speed: ParticleRange(1, 3),
            gravity: ParticleRange(1),
            collision: ParticleCollisionSpec(
              mode: ParticleCollisionMode.world,
              bounce: 0.2,
            ),
          ),
        ],
      );
      final sim = ParticlePreview(path: 'a.particles.json')..show(falling);
      addTearDown(sim.dispose);
      sim.setAim(ParticleAim.up, groundY: 0.5);
      sim.seek(2);
      final scene = Render3DScene();
      sim.write(scene, view());
      final d = scene.particles.single;
      expect(d.count, 20);
      for (var i = 0; i < d.count; i++) {
        expect(d.data[i * kParticleFloats + 1], lessThanOrEqualTo(0.5 + 0.01));
      }
    });
  });
}
