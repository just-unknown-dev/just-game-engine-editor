// What `just game cook` runs: a project's models and maps cooked into a
// folder of their own for one platform. The project stays as it is, what is
// cooked already is not cooked again, and one file that cannot be cooked
// does not keep the others from it.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine_editor/src/graphics/graphics_3d/release_cook.dart';
import 'package:just_game_engine_formats/just_game_engine_formats.dart' show AudioImportSettings, WaveFile;
import 'package:just_graphics_engine/just_graphics_engine.dart' show Ktx2;
import 'package:just_graphics_engine/testing.dart';

Future<Uint8List> _png(int w, int h) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..drawColor(const ui.Color(0xFF3366CC), ui.BlendMode.src)
    ..drawRect(
      ui.Rect.fromLTWH(0, 0, w / 2, h / 2),
      ui.Paint()..color = const ui.Color(0xFFEEAA33),
    );
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

/// A quad with [png] on it.
GlbWriter _sign(Uint8List png) {
  final w = GlbWriter();
  final texture = w.addTexture(w.addImage(png));
  final mesh = w.addMesh([
    {
      'attributes': {
        'POSITION': w.addFloats(
          [0, 0, 0, 1, 0, 0, 1, 1, 0],
          'VEC3',
          withBounds: true,
        ),
        'TEXCOORD_0': w.addFloats([0, 0, 1, 0, 1, 1], 'VEC2'),
      },
      'material': w.addMaterial({
        'pbrMetallicRoughness': {
          'baseColorTexture': {'index': texture},
        },
      }),
    },
  ]);
  w.setScene([
    w.addNode({'mesh': mesh}),
  ]);
  return w;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const sign = 'assets/models/sign.glb', wall = 'assets/textures/wall.png';
  late Directory project, out;

  Map<String, List<int>> files(Directory folder) => {
    for (final f in folder.listSync(recursive: true).whereType<File>())
      f.path.substring(folder.path.length + 1).replaceAll(r'\', '/'): f
          .readAsBytesSync(),
  };

  setUp(() async {
    project = Directory.systemTemp.createTempSync('jge_release');
    out = Directory.systemTemp.createTempSync('jge_cooked');
    addTearDown(() {
      project.deleteSync(recursive: true);
      out.deleteSync(recursive: true);
    });
    final png = await _png(128, 64);
    File('${project.path}/$sign')
      ..createSync(recursive: true)
      ..writeAsBytesSync(_sign(png).toGlb());
    File('${project.path}/$wall')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png);
  });

  ReleaseCook cook(TextureCompression compression) => ReleaseCook(
    root: project.path,
    out: out.path,
    compression: compression,
  );

  test('a model is cooked beside the project, its textures packed', () async {
    final before = files(project);
    final plain = await cook(TextureCompression.none).model(sign);
    expect(plain.error, isNull);
    expect(plain.output, '$sign.jmodel');
    expect(plain.fresh, isFalse);

    final packed = await cook(TextureCompression.etc2).model(sign);
    expect(packed.error, isNull);
    expect(packed.fresh, isFalse, reason: 'the plain copy will not do');
    expect(
      packed.textureBytes,
      lessThan(plain.textureBytes / 3),
      reason: 'a texel in a byte or a half, not four',
    );
    final model = CookedModel.read(
      File('${out.path}/${packed.output}').readAsBytesSync(),
    );
    expect(model.images.single.levels, isNotEmpty);
    expect(files(project), before, reason: 'the project stays as it is');
  });

  test('what is cooked already is not cooked again, until its file '
      'changes', () async {
    final c = cook(TextureCompression.bc7);
    await c.model(sign);
    await c.map(wall, srgb: true);
    expect((await c.model(sign)).fresh, isTrue);
    expect((await c.map(wall, srgb: true)).fresh, isTrue);
    expect(
      (await c.map(wall, srgb: false)).fresh,
      isFalse,
      reason: 'the same picture as numbers is another texture',
    );

    final png = await _png(64, 64);
    File('${project.path}/$sign').writeAsBytesSync(_sign(png).toGlb());
    File('${project.path}/$wall').writeAsBytesSync(png);
    expect((await c.model(sign)).fresh, isFalse);
    expect((await c.map(wall, srgb: false)).fresh, isFalse);
  });

  test("a map and a sound are cooked as their import settings say", () async {
    void settings(String path, Map<String, Object?> json) =>
        File('${project.path}/$path.import.json').writeAsStringSync(jsonEncode(json));
    settings(wall, const TextureImportSettings(maxSize: 32, compression: TextureCompression.none).toJson());
    final c = cook(TextureCompression.etc2);
    final map = await c.map(wall, srgb: true);
    final top = Ktx2.read(File('${out.path}/${map.output}').readAsBytesSync()).levels.first;
    expect((top.width, top.height), (32, 16));
    expect(top, isA<RgbaImage>(), reason: 'never packed, a phone or not');
    expect((await c.map(wall, srgb: true)).fresh, isTrue);
    settings(wall, const TextureImportSettings(maxSize: 64).toJson());
    expect((await c.map(wall, srgb: true)).fresh, isFalse);

    const hit = 'assets/hit.wav';
    final tone = Float32List.fromList([for (var i = 0; i < 4410; i++) i % 100 / 200]);
    File('${project.path}/$hit').writeAsBytesSync(WaveFile([tone, tone], sampleRate: 44100).write());
    settings(hit, const AudioImportSettings(mono: true).toJson());
    final sound = await c.sound(hit);
    expect(sound.error, isNull);
    expect(sound.output, hit, reason: 'in its own place');
    expect(sound.bytes, closeTo(sound.sourceBytes / 2, 100));
    expect(WaveFile.read(File('${out.path}/$hit').readAsBytesSync()).channels, hasLength(1));
    expect((await c.sound(hit)).fresh, isTrue);
    settings(hit, const AudioImportSettings(mono: true, maxSampleRate: 22050).toJson());
    expect((await c.sound(hit)).fresh, isFalse);
    File('${project.path}/$hit').writeAsStringSync('OggS');
    expect((await c.sound(hit)).error, isNotEmpty);
  });

  test("a model that ships cooked has its textures packed", () async {
    await cook(TextureCompression.none).model(sign);
    const proxy = 'assets/hlod/block.jmodel';
    File('${project.path}/$proxy')
      ..createSync(recursive: true)
      ..writeAsBytesSync(File('${out.path}/$sign.jmodel').readAsBytesSync());
    final c = cook(TextureCompression.etc2);
    final packed = await c.model(proxy);
    expect(packed.error, isNull);
    expect(packed.output, proxy, reason: 'read at the same path');
    expect((await c.model(proxy)).fresh, isTrue);
  });

  test('a job tells what came of each file, one that is broken too', () async {
    File('${project.path}/assets/models/broken.glb').writeAsStringSync('no');
    final job = File('${out.path}/job.json')
      ..writeAsStringSync(
        jsonEncode({
          'root': project.path,
          'out': '${out.path}/cooked',
          'compression': 'etc2',
          'models': ['assets/models/broken.glb', sign],
          'maps': {wall: true},
          'result': '${out.path}/result.json',
        }),
      );
    await ReleaseCook.runJob(job.path);
    final result =
        jsonDecode(File('${out.path}/result.json').readAsStringSync()) as Map;
    final [broken as Map, good as Map] = result['models'] as List;
    expect(broken['error'], isNotEmpty);
    expect(broken['output'], isNull);
    expect(good['error'], isNull);
    final map = (result['maps'] as List).single as Map;
    expect(map['output'], Ktx2.cookedOf(wall));
    expect(
      files(Directory('${out.path}/cooked')).keys,
      unorderedEquals(['$sign.jmodel', Ktx2.cookedOf(wall)]),
    );
  });
}
