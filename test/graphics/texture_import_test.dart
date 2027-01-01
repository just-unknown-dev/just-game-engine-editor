// A picture's import settings: kept beside it, seen as it will ship, and
// never lost to a closed window.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Material;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine.dart' show World;
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine_editor/src/graphics/graphics_3d/texture_imports.dart';
import 'package:just_game_engine_editor/src/graphics/graphics_3d/texture_workspace.dart';

import '../support/real_io.dart';

Future<Uint8List> _png(int w, int h) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const Color(0xFF3366CC), BlendMode.src);
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const wall = 'assets/maps/wall.png';
  late Directory dir;
  late TextureImports imports;

  Future<void> project() async {
    dir = Directory.systemTemp.createTempSync('jge_texture');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/$wall')
      ..createSync(recursive: true)
      ..writeAsBytesSync(await _png(256, 128));
    File('${dir.path}/assets/wall.material.json').writeAsStringSync(
      jsonEncode({'formatVersion': 1, 'colorMap': wall, 'normalMap': wall}),
    );
    File('${dir.path}/assets/bad.material.json').writeAsStringSync('{');
    imports = TextureImports(root: dir.path);
  }

  test('settings are kept beside the picture, and the defaults in no '
      'file', () async {
    await project();
    final beside = File('${dir.path}/$wall.import.json');
    expect(imports.settingsOf(wall).isDefault, isTrue);
    const settings = TextureImportSettings(
      maxSize: 512,
      compression: TextureCompression.bc7,
    );
    await imports.save(wall, settings);
    expect(imports.settingsOf(wall), settings);
    await imports.save(wall, const TextureImportSettings());
    expect(beside.existsSync(), isFalse);
    beside.writeAsStringSync('{"formatVersion": 99}');
    expect(imports.settingsOf(wall).isDefault, isTrue);
    expect(imports.isWritable('packages/kit/assets/a.png'), isFalse);
    await expectLater(
      imports.save('packages/kit/assets/a.png', settings),
      throwsUnsupportedError,
    );
  });

  test('what uses it, and what shipping it comes to', () async {
    await project();
    expect(await imports.usesOf(wall), [
      (material: 'assets/wall.material.json', map: 'colour', srgb: true),
      (material: 'assets/wall.material.json', map: 'normal', srgb: false),
    ]);
    expect(await imports.usesOf('assets/maps/other.png'), isEmpty);
    final file = File('${dir.path}/$wall').readAsBytesSync();
    Future<ShippedTexture> on(
      TextureCompression platform, [
      TextureImportSettings settings = const TextureImportSettings(),
    ]) => TextureImports.ship(
      file,
      srgb: true,
      settings: settings,
      platform: platform,
    );
    final windows = await on(TextureCompression.none);
    final phone = await on(TextureCompression.etc2);
    expect((phone.width, phone.height), (256, 128));
    expect((windows.isPacked, phone.isPacked), (false, true));
    // Solid: half a byte a pixel, not four.
    expect(phone.gpuBytes, closeTo(windows.gpuBytes / 8, 200));
    expect(phone.pixels.length, 256 * 128 * 4);
    for (final (i, v) in [0x33, 0x66, 0xCC, 0xFF].indexed) {
      expect(phone.pixels[i], closeTo(v, 8));
    }
    final small = await on(
      TextureCompression.etc2,
      const TextureImportSettings(
        maxSize: 64,
        compression: TextureCompression.none,
      ),
    );
    expect((small.width, small.height, small.isPacked), (64, 32, false));
  });

  testWidgets('the window: looked at on each device, undone, saved, and '
      'asked about', (tester) async {
    tester.view
      ..physicalSize = const Size(1400, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(project);
    final scope = EditorScope(world: World()..initialize(), modules: const []);
    addTearDown(scope.dispose);
    final key = GlobalKey<TextureWorkspaceState>();
    var closed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextureWorkspace(
            key: key,
            path: wall,
            imports: imports,
            loadOnStart: false,
            workspace: WorkspaceContext(
              scope: scope,
              path: wall,
              onClose: () => closed++,
            ),
          ),
        ),
      ),
    );
    final state = key.currentState!;
    await tester.runAsync(state.load);
    await tester.pump();
    expect(find.text('wall.material.json · normal'), findsOneWidget);
    expect(state.shipped!.isPacked, isTrue, reason: 'a phone at first');
    expect(find.textContaining('256 × 128   ·   GPU memory'), findsOneWidget);

    await tester.tap(find.text('Windows, web'));
    await pumpUntil(
      tester,
      () => state.shipped?.isPacked == false,
      what: 'the picture as Windows has it',
    );
    await tester.tap(find.text('Android, iOS'));
    await tester.pump();
    await tester.tap(find.text('256'));
    await tester.pump();
    final window = tester
        .state<ImportSettingsWindowState<TextureImportSettings>>(
          find.byType(ImportSettingsWindow<TextureImportSettings>),
        );
    expect(window.settings.maxSize, 256);
    expect(window.dirty, isTrue);
    window.undo();
    expect(window.dirty, isFalse);
    window
      ..redo()
      ..edit(window.settings.copyWith(compression: TextureCompression.bc7));

    // The ✕ asks first.
    await tester.tap(find.byTooltip('Close'));
    // Not until it settles: the picture is still being packed.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(closed, 0);
    await tester.tap(find.text('Save'));
    await pumpUntil(tester, () => closed == 1, what: 'the window to close');
    expect(
      imports.settingsOf(wall),
      const TextureImportSettings(
        maxSize: 256,
        compression: TextureCompression.bc7,
      ),
    );
    await tester.pumpWidget(const SizedBox());
  });
}
