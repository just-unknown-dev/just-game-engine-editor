// The decal window: it opens on a decal (the workspace's samples too) and
// lays it on each of the stage's surfaces; an edit lays them all again as
// they were and the preview follows; a click lays one where it lands and
// Spray lays many while held; the moving box's decals ride along with
// nothing built a frame; edits undo and redo, and Save writes a file the
// game reads back the same (keeping what it doesn't know). A new decal
// opens with the presets to start from; problems are listed. There is no
// GPU in a widget test: the decals are laid and counted, not drawn.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine_editor/src/decals/decals.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('jge_decals_ws');
    addTearDown(() async {
      for (var i = 0; i < 50; i++) {
        try {
          dir.deleteSync(recursive: true);
          return;
        } on FileSystemException {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }
    });
  });

  void write(String path, String text) {
    File('${dir.path}/$path')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
  }

  Future<DecalWorkspaceState> open(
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
    final key = GlobalKey<DecalWorkspaceState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DecalWorkspace(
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
    // The first frame lays the preview out; then the file is read and the
    // decals laid.
    await tester.pump(const Duration(milliseconds: 16));
    await tester.runAsync(state.load);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    return state;
  }

  Future<void> frames(WidgetTester tester, [int n = 4]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  // Ends the test with the window gone: its ticker stops with it.
  Future<void> close(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox());

  testWidgets('opens: its cards, and the decal laid on each surface', (
    tester,
  ) async {
    write('decals/hole.decal.json', DecalPreset.bulletHole.file.encode());
    final state = await open(tester, 'decals/hole.decal.json');
    expect(state.loaded, isTrue);
    expect(state.decal, DecalPreset.bulletHole.file);
    expect(find.text('hole.decal.json'), findsOneWidget);
    for (final card in ['look', 'shape', 'life', 'surfaces']) {
      await tester.scrollUntilVisible(
        find.byKey(ValueKey('card:$card')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('cards')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.byKey(ValueKey('card:$card')), findsOneWidget, reason: card);
    }
    expect(find.textContaining('PROBLEMS'), findsNothing);
    // A small decal: four round each of seven points.
    final preview = state.previewDecals;
    expect(preview.attached, isTrue);
    expect(preview.liveDecals, 28);
    await frames(tester);
    final laid = preview.decals!.decals.where((d) => d.isLaid).length;
    expect(laid, 28, reason: 'each lies on something');
    expect(preview.triangles, greaterThan(28 * 2));
    // The stage's static decals in one mesh, the moving box's in its own.
    expect(preview.meshes, 2);
    expect(state.drawCalls, preview.meshes + 6);
    expect(find.textContaining('28 decals'), findsOneWidget);
    expect(
      find.text('No GPU for a picture: the decals are still laid.'),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('an edit lays every decal again, as they were', (tester) async {
    write('scorch.decal.json', DecalPreset.scorch.file.encode());
    final state = await open(tester, 'scorch.decal.json');
    final preview = state.previewDecals;
    await frames(tester);
    final count = preview.liveDecals;
    final relays = preview.relays;
    final widths = [for (final d in preview.decals!.decals) d.width];
    // Half the size: every decal laid again, each half as wide as it was.
    state.change(
      (f) => f.copyWith(size: (f.size.$1 / 2, f.size.$2 / 2)),
      label: 'Size',
    );
    await frames(tester);
    expect(preview.file.size, (0.45, 0.65));
    expect(preview.relays, relays + 1);
    expect(preview.liveDecals, count);
    final halves = [for (final d in preview.decals!.decals) d.width];
    for (var i = 0; i < widths.length; i++) {
      expect(halves[i], closeTo(widths[i] / 2, 1e-9));
    }
    // A slider dragged: the preview follows, no undo step yet.
    state.preview((f) => f.copyWith(opacity: 0.4), rebuild: false);
    await frames(tester);
    expect(preview.file.opacity, 0.4);
    expect(state.decal.opacity, DecalPreset.scorch.file.opacity);
    state.endPreview();
    await frames(tester);
    expect(preview.file.opacity, DecalPreset.scorch.file.opacity);
    // A built-in decal picked from the grid.
    await tester.tap(find.byKey(const ValueKey('sprite:crack')));
    await frames(tester);
    expect(state.decal.sprite, 'crack');
    expect(preview.file.sprite, 'crack');
    await close(tester);
  });

  testWidgets('a click lays one where it lands; Spray lays many', (
    tester,
  ) async {
    write('splat.decal.json', DecalPreset.splat.file.encode());
    final state = await open(tester, 'splat.decal.json');
    final preview = state.previewDecals;
    state.clearDecals();
    await frames(tester);
    expect(preview.liveDecals, 0);
    final area = tester.getRect(find.byKey(const ValueKey('preview:area')));
    // The middle of the view: the wall or the floor.
    await tester.tapAt(area.center);
    await frames(tester);
    expect(preview.liveDecals, 1);
    expect(preview.decals!.decals.single.isLaid, isTrue);
    // Spray: held for half a second, about thirty a second.
    state.setSpray(true);
    final gesture = await tester.startGesture(
      area.center,
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.moveBy(const Offset(40, 0));
    await frames(tester, 6);
    await gesture.up();
    await frames(tester);
    expect(preview.liveDecals, greaterThan(10));
    final after = preview.liveDecals;
    await frames(tester, 10);
    expect(preview.liveDecals, after, reason: 'none once let go');
    state.setSpray(false);
    // A drag turns the view instead of laying one.
    await tester.dragFrom(area.center, const Offset(80, 0));
    await frames(tester);
    expect(preview.liveDecals, after);
    await close(tester);
  });

  testWidgets("the moving box's decals ride along, nothing built a frame", (
    tester,
  ) async {
    write('grime.decal.json', DecalPreset.splat.file.encode());
    final state = await open(tester, 'grime.decal.json');
    final preview = state.previewDecals;
    await frames(tester);
    expect(preview.moving, isTrue);
    final built = preview.rebuilds;
    final scene = Render3DScene();
    preview.write(scene);
    // The last mesh is the moving box's decals'.
    final riding = scene.decals.last;
    final x0 = riding.world.storage[12];
    await frames(tester, 30);
    preview.write(scene);
    expect(scene.decals.last.world.storage[12], isNot(closeTo(x0, 1e-3)));
    expect(preview.rebuilds, built, reason: 'no mesh built as it moves');
    // Stopped, the window stops drawing.
    state.setMoving(false);
    await frames(tester, 8);
    expect(state.previewTicking, isFalse);
    await close(tester);
  });

  testWidgets('undo, redo, and Save writes a file the game reads the same', (
    tester,
  ) async {
    write(
      'hole.decal.json',
      '{"formatVersion": 1, "size": [0.07, 0.1], "note": "keep me"}\n',
    );
    final reloads = <String>[];
    final state = await open(tester, 'hole.decal.json', reloaded: reloads.add);
    state.change((f) => f.copyWith(depth: 0.2), label: 'Depth');
    state.change((f) => f.copyWith(color: 0xFF336699), label: 'Tint');
    await frames(tester);
    expect(state.dirty, isTrue);
    state.undo();
    expect(state.decal.color, 0xFFFFFFFF);
    expect(state.decal.depth, 0.2);
    state.redo();
    expect(state.decal.color, 0xFF336699);
    late bool saved;
    await tester.runAsync(() async => saved = await state.save());
    expect(saved, isTrue);
    expect(state.dirty, isFalse);
    expect(reloads, ['hole.decal.json']);
    final text = File('${dir.path}/hole.decal.json').readAsStringSync();
    expect(jsonDecode(text)['note'], 'keep me');
    // The game's own reader takes it as the window shows it.
    final files = DecalFiles3D(
      (path) async => Uint8List.fromList(utf8.encode(text)),
    );
    final data = await tester.runAsync(() => files.load('hole.decal.json'));
    expect(data!.file, state.decal);
    expect(data.file.depth, 0.2);
    await close(tester);
  });

  testWidgets('a new decal offers the presets; one replaces it, one step', (
    tester,
  ) async {
    write('decal.decal.json', DecalPreset.starter.encode());
    final state = await open(tester, 'decal.decal.json', fresh: true);
    expect(state.offersPresets, isTrue);
    for (final p in DecalPreset.all) {
      expect(find.byKey(ValueKey('preset:${p.id}')), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('preset:arrow')));
    await frames(tester);
    expect(state.decal, DecalPreset.arrow.file);
    expect(state.offersPresets, isFalse);
    expect(state.previewDecals.file.sprite, 'arrow');
    state.undo();
    expect(state.decal, DecalPreset.starter);
    await close(tester);
  });

  testWidgets("what is wrong with it is listed", (tester) async {
    write('bad.decal.json', const DecalFile().encode());
    final state = await open(tester, 'bad.decal.json');
    state.change(
      (f) => f.copyWith(size: (0.3, 0.1), angleFade: (60, 120)),
      label: 'Break it',
    );
    await frames(tester);
    expect(find.textContaining('PROBLEMS (2)'), findsOneWidget);
    expect(find.textContaining('smallest first'), findsOneWidget);
    expect(find.textContaining('Past 90°'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the sample decals open', (tester) async {
    final samples = Directory('../../assets/decals');
    if (!samples.existsSync()) return;
    for (final f in samples.listSync().whereType<File>()) {
      final name = f.uri.pathSegments.last;
      write(name, f.readAsStringSync());
      final state = await open(tester, name);
      expect(state.loaded, isTrue, reason: name);
      expect(state.problems(), isEmpty, reason: name);
      await frames(tester);
      expect(state.previewDecals.liveDecals, greaterThan(0), reason: name);
      await close(tester);
    }
  });

  test('every preset is a valid decal the game reads back the same', () {
    for (final p in DecalPreset.all) {
      expect(p.file.validate(), isEmpty, reason: p.id);
      expect(DecalFile.parse(p.file.encode()), p.file, reason: p.id);
      if (p.file.texture.isEmpty) {
        expect(DecalSprites.byName, contains(p.file.sprite), reason: p.id);
      }
    }
  });

  test('New decal makes decal.decal.json, then decal_2', () async {
    final module = BuiltInDecalsModule(root: dir.path);
    Directory('${dir.path}/assets/decals').createSync(recursive: true);
    final first = await module.newDecal('assets/decals');
    final second = await module.newDecal('assets/decals/');
    expect(first, 'assets/decals/decal.decal.json');
    expect(second, 'assets/decals/decal_2.decal.json');
    final text = File('${dir.path}/$first').readAsStringSync();
    expect(DecalFile.parse(text), DecalPreset.starter);
    module.dispose();
  });
}
