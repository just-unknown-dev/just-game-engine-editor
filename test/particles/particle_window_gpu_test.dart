@Tags(['gpu'])
library;

// The particle window on a real GPU: its preview draws the effect being
// edited (bright particles over the backdrop), and pictures of the window
// are saved to build/particle_window/ — the workspace's sample effects
// where this package is in the workspace, and a few presets:
//
//   dart run tool/test_gpu.dart test/particles/particle_window_gpu_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_graphics_engine/testing.dart';
import 'package:just_game_engine_editor/src/particles/particles.dart';

/// One picture: an effect, what is picked, and when it is paused.
final class _Shot {
  const _Shot(
    this.name,
    this.file, {
    required this.at,
    this.select = 0,
    this.aim,
    this.zoom = 0,
    this.floor = false,
  });

  final String name;
  final String file;
  final double at;
  final int select;
  final ParticleAim? aim;
  final int zoom;
  final bool floor;
}

void main() {
  final skip = gpuUnavailableReason();
  final samples = Directory('../../assets/particles');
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

    // (A button's label, with no family of its own, still shows the test
    // font's blocks.)
    await load('Roboto', [
      'roboto-regular.ttf',
      'roboto-medium.ttf',
      'roboto-bold.ttf',
    ]);
    await load('MaterialIcons', ['materialicons-regular.otf']);
  });

  setUp(() {
    dir = Directory.systemTemp.createTempSync('jge_particle_window');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  final shots = [
    if (samples.existsSync()) ...[
      const _Shot(
        'muzzle_flash',
        'muzzle_flash.particles.json',
        at: 0.03,
        zoom: 2,
      ),
      const _Shot('hit_spark', 'hit_spark.particles.json', at: 0.12, select: 2),
      const _Shot(
        'hit_dust',
        'hit_dust.particles.json',
        at: 0.35,
        aim: ParticleAim.up,
      ),
    ],
    const _Shot('fire', 'fire.particles.json', at: 1.2),
    const _Shot(
      'explosion',
      'explosion.particles.json',
      at: 0.12,
      select: 1,
      zoom: 2,
      floor: true,
    ),
    const _Shot('sparks', 'sparks.particles.json', at: 1.5),
    // The extras: a trail, lit meshes bouncing off the grid, soft smoke
    // meeting the floor.
    const _Shot('tracer', 'tracer.particles.json', at: 0.05, zoom: 1),
    const _Shot(
      'debris',
      'debris.particles.json',
      at: 0.7,
      aim: ParticleAim.up,
      zoom: 2,
      floor: true,
    ),
    const _Shot(
      'smoke_soft',
      'smoke.particles.json',
      at: 2,
      aim: ParticleAim.up,
      floor: true,
    ),
  ];

  for (final shot in shots) {
    testWidgets('the window on ${shot.name}', (tester) async {
      final text = switch (shot.name) {
        'fire' => ParticlePreset.fire.file.encode(),
        'explosion' => ParticlePreset.explosion.file.encode(),
        'sparks' => ParticlePreset.sparks.file.encode(),
        'tracer' => ParticlePreset.tracer.file.encode(),
        'debris' => ParticlePreset.debris.file.encode(),
        'smoke_soft' => ParticlePreset.smoke.file.encode(),
        _ => File('${samples.path}/${shot.file}').readAsStringSync(),
      };
      File('${dir.path}/${shot.file}').writeAsStringSync(text);

      tester.view.physicalSize = const Size(1640, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final scope = EditorScope(
        world: World()..initialize(),
        modules: const [],
      );
      addTearDown(scope.dispose);
      final renderer = ParticlePreviewRenderer(root: dir.path);
      final key = GlobalKey<ParticleEffectWorkspaceState>();
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(brightness: Brightness.dark),
            home: Scaffold(
              body: ParticleEffectWorkspace(
                key: key,
                path: shot.file,
                root: dir.path,
                renderer: renderer,
                workspace: WorkspaceContext(
                  scope: scope,
                  onClose: () {},
                  path: shot.file,
                ),
                loadOnStart: false,
              ),
            ),
          ),
        ),
      );
      final state = key.currentState!;
      await tester.runAsync(state.load);
      // The renderer starts, the view is laid out and framed.
      for (var i = 0; i < 30 && !state.previewHasPicture; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      if (shot.aim case final aim?) state.setAim(aim);
      state.select(shot.select);
      if (shot.floor) state.setFloor(true);
      for (var i = 0; i < shot.zoom; i++) {
        state.zoomBy(1);
      }
      // Paused at a moment that shows it.
      state.togglePlay();
      state.seek(shot.at);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pump(const Duration(milliseconds: 16));
      expect(state.previewHasPicture, isTrue, reason: 'drawn on the GPU');
      expect(state.previewSimulation.liveParticles, greaterThan(0));
      expect(state.drawCalls, greaterThan(0));

      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = (await tester.runAsync(() => render.toImage()))!;
      final png = (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.png),
      ))!;
      final out = File('build/particle_window/${shot.name}.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png.buffer.asUint8List());
      // The preview's middle holds more than the backdrop: particles.
      final pixels = (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!;
      final previewRect = tester.getRect(
        find.byKey(const ValueKey('preview:area')),
      );
      var bright = 0;
      for (var y = previewRect.top.toInt(); y < previewRect.bottom; y += 3) {
        for (var x = previewRect.left.toInt(); x < previewRect.right; x += 3) {
          final o = (y * image.width + x) * 4;
          final sum =
              pixels.getUint8(o) +
              pixels.getUint8(o + 1) +
              pixels.getUint8(o + 2);
          if (sum > 300) bright++;
        }
      }
      image.dispose();
      expect(bright, greaterThan(0), reason: 'particles in ${out.path}');
      await tester.pumpWidget(const SizedBox());
    }, skip: skip != null);
  }
}
