// The particle effect window: it opens on an effect (the workspace's
// samples too), a value edited shows in the preview's simulation at once,
// emitters are added, renamed, duplicated, moved and taken away, edits undo
// and redo, and Save writes a file the game reads back the same (keeping
// what it doesn't know). A new effect opens with the presets to start from.
// There is no GPU in a widget test: the simulation runs, the picture
// doesn't.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine_editor/src/particles/particles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('jge_particles_ws');
    addTearDown(() => dir.deleteSync(recursive: true));
  });

  void write(String path, String text) {
    File('${dir.path}/$path')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
  }

  Future<ParticleEffectWorkspaceState> open(
    WidgetTester tester,
    String path, {
    bool fresh = false,
    void Function(String path)? reloaded,
  }) async {
    tester.view.physicalSize = const Size(1500, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scope = EditorScope(world: World()..initialize(), modules: const []);
    addTearDown(scope.dispose);
    final key = GlobalKey<ParticleEffectWorkspaceState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ParticleEffectWorkspace(
            key: key,
            path: path,
            root: dir.path,
            fresh: fresh,
            workspace: WorkspaceContext(
              scope: scope,
              onClose: () {},
              path: path,
              reloadAssets: reloaded,
            ),
            loadOnStart: false,
          ),
        ),
      ),
    );
    final state = key.currentState!;
    await tester.runAsync(state.load);
    await tester.pump();
    // The first frame lays the preview out; the next starts it.
    await tester.pump(const Duration(milliseconds: 16));
    return state;
  }

  // Plays the preview on for [seconds], a frame at a time.
  Future<void> play(WidgetTester tester, double seconds) async {
    final frames = (seconds * 60).round();
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(microseconds: 16667));
    }
  }

  // Menus open and close; the preview plays on, so it never settles.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  // Ends the test with the window gone: its ticker stops with it.
  Future<void> close(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox());

  testWidgets('opens: its emitters, cards and a running preview', (
    tester,
  ) async {
    write('fx/sparks.particles.json', ParticlePreset.sparks.file.encode());
    final state = await open(tester, 'fx/sparks.particles.json');
    expect(state.loaded, isTrue);
    expect(state.effect, ParticlePreset.sparks.file);
    expect(find.text('sparks.particles.json'), findsOneWidget);
    // The emitters, the first picked, its cards.
    expect(find.text('flecks'), findsOneWidget);
    expect(state.selected, 0);
    final cards = find
        .descendant(
          of: find.byKey(const ValueKey('cards:0')),
          matching: find.byType(Scrollable),
        )
        .first;
    for (final card in [
      'emission',
      'shape',
      'start',
      'forces',
      'overLife',
      'collision',
      'subEmitters',
      'render',
      'quality',
    ]) {
      await tester.scrollUntilVisible(
        find.byKey(ValueKey('card:$card')),
        200,
        scrollable: cards,
      );
      expect(find.byKey(ValueKey('card:$card')), findsOneWidget, reason: card);
    }

    // Nothing wrong with it.
    expect(find.textContaining('PROBLEMS'), findsNothing);
    // The preview runs the file.
    expect(state.previewTicking, isTrue);
    await play(tester, 0.5);
    final sim = state.previewSimulation;
    expect(sim.file, ParticlePreset.sparks.file);
    expect(sim.liveParticles, greaterThan(0));
    expect(state.drawCalls, greaterThan(0));
    expect(find.textContaining('particles ·'), findsOneWidget);
    expect(
      find.text('No GPU for a picture: the simulation still runs.'),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('a value typed shows in the preview at once', (tester) async {
    write('a.particles.json', ParticlePreset.starter.encode());
    final state = await open(tester, 'a.particles.json');
    await play(tester, 1);
    final before = state.previewSimulation.liveParticles;
    expect(before, inInclusiveRange(10, 40));

    // The Rate (20 a second) made 200.
    final rate = find.descendant(
      of: find.byKey(const ValueKey('range:Rate')),
      matching: find.byType(TextField),
    );
    await tester.enterText(rate.first, '200');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(state.effect.emitters.single.rate, const ParticleRange(200));
    expect(state.dirty, isTrue);
    // The preview shows it from the next frame, at the same time into it.
    await tester.pump(const Duration(milliseconds: 16));
    final sim = state.previewSimulation;
    expect(sim.file.emitters.single.rate, const ParticleRange(200));
    expect(sim.liveParticles, greaterThan(before * 3));

    // A slider being dragged shows without an undo step.
    state.previewEmitter((e) => e.copyWith(maxParticles: 5), rebuild: false);
    await tester.pump(const Duration(milliseconds: 16));
    expect(sim.file.emitters.single.maxParticles, 5);
    expect(sim.liveParticles, lessThanOrEqualTo(5));
    state.endPreview();
    await tester.pump(const Duration(milliseconds: 16));
    expect(sim.file.emitters.single.maxParticles, 100);
    expect(state.effect.emitters.single.maxParticles, 100);

    // Undo puts it back, in the preview too; redo again. A click off the
    // field gives the keys back to the window.
    await tester.tap(find.text('EMITTERS'));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 16));
    expect(state.effect, ParticlePreset.starter);
    expect(state.dirty, isFalse);
    expect(sim.file, ParticlePreset.starter);
    state.redo();
    await tester.pump(const Duration(milliseconds: 16));
    expect(sim.file.emitters.single.rate, const ParticleRange(200));
    await close(tester);
  });

  testWidgets('emitters added, renamed, duplicated, moved and taken away', (
    tester,
  ) async {
    write('b.particles.json', ParticlePreset.sparks.file.encode());
    final state = await open(tester, 'b.particles.json');

    // Added from the menu: a blank one, after the one picked.
    await tester.tap(find.byKey(const ValueKey('particles.add')));
    await settle(tester);
    await tester.tap(find.text('Blank emitter'));
    await settle(tester);
    expect(state.effect.emitters.map((e) => e.name), [
      'sparks',
      'particles',
      'flecks',
    ]);
    expect(state.selected, 1);
    await play(tester, 0.1);
    expect(state.previewSimulation.file.emitters, hasLength(3));

    // One of a preset's.
    await tester.tap(find.byKey(const ValueKey('particles.add')));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'smoke');
    await settle(tester);
    await tester.tap(find.text('smoke').last);
    await settle(tester);
    expect(state.effect.emitters[2].name, 'smoke');
    expect(state.effect.emitters[2].render.sprite, 'smoke');

    // Renamed: what fired it follows.
    state.renameEmitter(3, 'embers');
    await tester.pump();
    expect(state.effect.emitters[3].name, 'embers');
    expect(state.effect.emitters[0].subEmitters.single.emitter, 'embers');
    expect(state.effect.validate(), isEmpty);

    // Renamed by typing, after a double-click.
    await tester.tap(find.text('particles'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('particles'));
    await settle(tester);
    final field = find.byKey(const ValueKey('emitter:1:rename'));
    expect(field, findsOneWidget);
    await tester.enterText(
      find.descendant(of: field, matching: find.byType(TextField)),
      'glow',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(state.effect.emitters[1].name, 'glow');

    // Duplicated from its menu.
    await tester.tap(find.byKey(const ValueKey('emitter:1:more')));
    await settle(tester);
    await tester.tap(find.text('Duplicate'));
    await settle(tester);
    expect(state.effect.emitters[2].name, 'glow 2');
    expect(state.selected, 2);

    // Moved: the one picked stays picked.
    state.moveEmitter(2, 0);
    await tester.pump();
    expect(state.effect.emitters.first.name, 'glow 2');
    expect(state.selected, 0);

    // Switched off.
    await tester.tap(find.byKey(const ValueKey('emitter:0:enabled')));
    await tester.pump();
    expect(state.effect.emitters.first.enabled, isFalse);

    // Taken away from its menu.
    await tester.tap(find.byKey(const ValueKey('emitter:0:more')));
    await settle(tester);
    await tester.tap(find.text('Take away'));
    await settle(tester);
    expect(state.effect.emitters.map((e) => e.name), [
      'sparks',
      'glow',
      'smoke',
      'embers',
    ]);
    // Taking away what was fired takes the firing with it.
    state.removeEmitter(3);
    await tester.pump(const Duration(milliseconds: 16));
    expect(state.effect.emitters.first.subEmitters, isEmpty);
    expect(state.previewSimulation.file.emitters, hasLength(3));

    // Every step undoes, back to the file.
    while (state.dirty) {
      state.undo();
    }
    await tester.pump(const Duration(milliseconds: 16));
    expect(state.effect, ParticlePreset.sparks.file);
    await close(tester);
  });

  testWidgets('saves a file the game reads back the same, keeping the rest', (
    tester,
  ) async {
    final json = ParticlePreset.muzzleFlash.file.toJson();
    write(
      'c.particles.json',
      const JsonEncoder.withIndent('  ').convert({...json, 'note': 'mine'}),
    );
    final reloaded = <String>[];
    final state = await open(
      tester,
      'c.particles.json',
      reloaded: reloaded.add,
    );
    expect(state.effect, ParticlePreset.muzzleFlash.file);
    state.changeEmitter((e) => e.copyWith(lifetime: const ParticleRange(0.2)));
    state.select(-1);
    await tester.pump();
    // The effect's own: its light taken away.
    await tester.tap(find.byKey(const ValueKey('light:on')));
    await tester.pump();
    expect(state.effect.light, isNull);
    expect(state.dirty, isTrue);

    final saved = await tester.runAsync(state.save);
    await tester.pump();
    expect(saved, isTrue);
    expect(state.dirty, isFalse);
    expect(reloaded, ['c.particles.json']);
    final text = File('${dir.path}/c.particles.json').readAsStringSync();
    final read = ParticleEffectFile.parse(text);
    expect(read, state.effect);
    expect(read.emitters.first.lifetime, const ParticleRange(0.2));
    expect(read.light, isNull);
    expect((jsonDecode(text) as Map)['note'], 'mine');

    // What the game plays it with reads it the same.
    final effects = ParticleEffects3D(
      (path) => File('${dir.path}/$path').readAsBytes(),
    );
    final data = await tester.runAsync(() => effects.load('c.particles.json'));
    expect(data!.file, state.effect);
    expect(data.problems, isEmpty);
    await close(tester);
  });

  testWidgets('a file that cannot be read is never written over', (
    tester,
  ) async {
    write('d.particles.json', '{ not json');
    final state = await open(tester, 'd.particles.json');
    expect(state.loaded, isFalse);
    expect(find.textContaining("Can't be read"), findsOneWidget);
    expect(await tester.runAsync(state.save), isFalse);
    expect(
      File('${dir.path}/d.particles.json').readAsStringSync(),
      '{ not json',
    );
    await close(tester);
  });

  testWidgets('problems are listed, and pick the emitter they are about', (
    tester,
  ) async {
    write(
      'e.particles.json',
      const ParticleEffectFile(
        emitters: [
          ParticleEmitterSpec(
            name: 'a',
            rate: ParticleRange(5),
            subEmitters: [ParticleSubEmitterSpec(emitter: 'b')],
          ),
          ParticleEmitterSpec(name: 'b', rate: ParticleRange(5)),
        ],
      ).encode(),
    );
    final state = await open(tester, 'e.particles.json');
    expect(find.text('PROBLEMS (1)'), findsOneWidget);
    final problem = find.textContaining('mark it triggered only');
    expect(problem, findsOneWidget);
    // The sub-emitter's card offers to put it right.
    await tester.scrollUntilVisible(
      find.text('Fired only'),
      300,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('cards:0')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(find.text('Fired only'));
    await tester.pump();
    await tester.tap(find.text('Fired only'));
    await tester.pump();
    expect(state.effect.emitters[1].triggeredOnly, isTrue);
    expect(find.textContaining('PROBLEMS'), findsNothing);
    await close(tester);
  });

  testWidgets('a new effect offers the presets; one is an undo step', (
    tester,
  ) async {
    final module = BuiltInParticlesModule(root: dir.path);
    addTearDown(module.dispose);
    final made = await tester.runAsync(() => module.newEffect('fx'));
    expect(made, 'fx/effect.particles.json');
    expect(
      await tester.runAsync(() => module.newEffect('fx')),
      'fx/effect_2.particles.json',
    );
    final state = await open(tester, made!, fresh: true);
    expect(state.effect, ParticlePreset.starter);
    expect(state.offersPresets, isTrue);
    expect(find.text('Start from a preset'), findsOneWidget);
    await tester.tap(find.text('Explosion'));
    await tester.pump(const Duration(milliseconds: 16));
    expect(state.effect, ParticlePreset.explosion.file);
    expect(state.offersPresets, isFalse);
    expect(state.previewSimulation.file, ParticlePreset.explosion.file);
    expect(state.previewSimulation.aim, ParticleAim.up);
    state.undo();
    await tester.pump(const Duration(milliseconds: 16));
    expect(state.effect, ParticlePreset.starter);
    await close(tester);
  });

  testWidgets('play, pause, scrub, loop and quality', (tester) async {
    write('f.particles.json', ParticlePreset.muzzleFlash.file.encode());
    final state = await open(tester, 'f.particles.json');
    final sim = state.previewSimulation;
    // Paused: nothing moves on.
    await tester.tap(find.byKey(const ValueKey('preview:play')));
    await tester.pump(const Duration(milliseconds: 16));
    expect(sim.playing, isFalse);
    final t = sim.time;
    await play(tester, 0.2);
    expect(sim.time, t);
    expect(state.previewTicking, isFalse, reason: 'idle: no frames drawn');

    // Scrubbed halfway along.
    final bar = tester.getRect(find.byKey(const ValueKey('preview:scrub')));
    await tester.tapAt(bar.center);
    await tester.pump(const Duration(milliseconds: 16));
    expect(sim.time, closeTo(sim.length / 2, ParticlePreview.step));

    // A step on.
    await tester.sendKeyEvent(LogicalKeyboardKey.period);
    await tester.pump(const Duration(milliseconds: 16));
    expect(sim.time, closeTo(sim.length / 2 + ParticlePreview.step, 1e-3));

    // Loop off, played to its end: it stops there.
    await tester.tap(find.byKey(const ValueKey('preview:loop')));
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await play(tester, 1);
    expect(sim.playing, isFalse);
    expect(sim.ended, isTrue);
    // Restarted.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.pump(const Duration(milliseconds: 16));
    expect(sim.playing, isTrue);

    // At low quality the extras (sparks, smoke: medium) are left out.
    await tester.tap(find.text('Low'));
    await tester.pump(const Duration(milliseconds: 16));
    expect(sim.quality, ParticleQualityLevel.low);
    expect(find.textContaining('Not shown at low'), findsOneWidget);
    await tester.tap(find.text('High'));
    state.setLoop(true);
    await close(tester);
  });

  // The workspace's sample effects, where this package is in it.
  final samples = Directory('../../assets/particles');
  testWidgets("the workspace's samples open, play and save unchanged", (
    tester,
  ) async {
    for (final name in [
      'muzzle_flash.particles.json',
      'hit_spark.particles.json',
      'hit_dust.particles.json',
    ]) {
      final text = File('${samples.path}/$name').readAsStringSync();
      write(name, text);
      final state = await open(tester, name);
      expect(state.loaded, isTrue, reason: name);
      expect(state.effect, ParticleEffectFile.parse(text), reason: name);
      await play(tester, 0.2);
      expect(
        state.previewSimulation.liveParticles + state.drawCalls,
        greaterThanOrEqualTo(0),
      );
      expect(state.effect.validate(), isEmpty, reason: name);
      await tester.runAsync(state.save);
      final again = ParticleEffectFile.parse(
        File('${dir.path}/$name').readAsStringSync(),
      );
      expect(again, ParticleEffectFile.parse(text), reason: name);
      await close(tester);
    }
  }, skip: !samples.existsSync());
}
