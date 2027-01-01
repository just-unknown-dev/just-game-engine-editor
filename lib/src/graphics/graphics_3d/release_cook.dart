import 'dart:convert';
import 'dart:typed_data';

import 'package:just_editor_core/io.dart';
import 'package:just_editor_core/just_editor_core.dart' show ProjectFiles;
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine_formats/just_game_engine_formats.dart' show AudioImportSettings, WaveFile;
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show CookedModel, Ktx2, ModelLodBuilder, cookModel, cookStamp, cookTexture, modelFilesOf, repackModel, textureStamp;

import 'model_cooking.dart';
import 'texture_imports.dart';

/// What [ReleaseCook] made of one file.
final class ReleaseCookedFile {
  /// The file at [path].
  const ReleaseCookedFile(
    this.path, {
    this.output,
    this.files = const [],
    this.sourceBytes = 0,
    this.bytes = 0,
    this.textureBytes = 0,
    this.fresh = false,
    this.warnings = const [],
    this.error,
  });

  /// The model, map or sound, a project path.
  final String path;

  /// The project path its cooked copy is read from in a game; null when it
  /// was not cooked.
  final String? output;

  /// The files a `.gltf` refers to (project paths), which its cooked copy
  /// holds too.
  final List<String> files;

  /// Bytes of the file and what it refers to, and of the cooked copy.
  final int sourceBytes, bytes;

  /// Bytes its textures take in the GPU's memory.
  final int textureBytes;

  /// Whether the cooked copy was there already, made from the same.
  final bool fresh;

  /// What the author should know.
  final List<String> warnings;

  /// Why it was not cooked; null when it was.
  final String? error;

  /// As a tool reads it.
  Map<String, Object?> toJson() => {
    'path': path,
    'output': ?output,
    'files': files,
    'sourceBytes': sourceBytes,
    'bytes': bytes,
    'textureBytes': textureBytes,
    'fresh': fresh,
    'warnings': warnings,
    'error': ?error,
  };
}

/// Cooks a project's models, material maps and sounds for a release, as
/// their import settings say, their textures packed as its platform's GPUs
/// read them, into a folder of their own: the project's files stay as they
/// are. `just game cook` runs it.
///
/// Decodes images with Flutter: run it where `dart:ui` is (a Flutter test,
/// or the editor).
final class ReleaseCook {
  /// Cooks the project at [root] into [out], packing textures as
  /// [compression] where a file's settings leave it open.
  ReleaseCook({
    required String root,
    required String out,
    required this.compression,
  }) : root = root.replaceAll(r'\', '/'),
       out = out.replaceAll(r'\', '/');

  /// The project folder.
  final String root;

  /// Where cooked copies go, each at its project path.
  final String out;

  /// How textures are packed.
  final TextureCompression compression;

  late final ModelCooking _models = ModelCooking(root: root);
  late final TextureImports _textures = TextureImports(root: root);

  /// Does what the job file at [path] asks — `root`, `out`, `compression`
  /// and the `models`, `maps` and `sounds` to cook — and writes what came
  /// of it to its `result`.
  static Future<void> runJob(String path) async {
    final job = jsonDecode(await File(path).readAsString()) as Map<String, dynamic>;
    final cook = ReleaseCook(
      root: job['root'] as String,
      out: job['out'] as String,
      compression: TextureCompression.values.byName(job['compression'] as String),
    );
    final models = [
      for (final p in job['models'] as List) await cook.model(p as String),
    ];
    final maps = [
      for (final MapEntry(:key, :value) in (job['maps'] as Map).entries)
        await cook.map(key as String, srgb: value as bool),
    ];
    final sounds = [
      // An older `just` names none.
      for (final p in job['sounds'] as List? ?? const []) await cook.sound(p as String),
    ];
    await ProjectFiles.writeString(
      job['result'] as String,
      jsonEncode({
        'models': [for (final f in models) f.toJson()],
        'maps': [for (final f in maps) f.toJson()],
        'sounds': [for (final f in sounds) f.toJson()],
      }),
    );
  }

  /// Cooks the model at [path] with its import settings.
  /// One cooked already with no file behind it (an HLOD's proxies) has its
  /// textures packed.
  Future<ReleaseCookedFile> model(String path) async {
    if (path.toLowerCase().endsWith(ModelImportSettings.cookedExtension)) return _repack(path);
    final output = ModelImportSettings.cookedOf(path);
    try {
      final source = File('$root/$path');
      final bytes = await source.readAsBytes();
      final folder = path.contains('/') ? path.substring(0, path.lastIndexOf('/') + 1) : '';
      final files = <String, Uint8List>{
        for (final f in modelFilesOf(bytes)) f: await File('$root/$folder$f').readAsBytes(),
      };
      var sourceBytes = bytes.length;
      for (final f in files.values) {
        sourceBytes += f.length;
      }
      final settings = _models.settingsOf(path);
      final stamp = cookStamp(
        bytes,
        settings,
        files: files,
        lodBuilder: ModelLodBuilder.installed,
        compression: compression,
      );
      ReleaseCookedFile done(Uint8List cooked, {required bool fresh, List<String> warnings = const []}) =>
          ReleaseCookedFile(
            path,
            output: output,
            files: [for (final f in files.keys) '$folder$f'],
            sourceBytes: sourceBytes,
            bytes: cooked.length,
            textureBytes: _textureBytes(cooked),
            fresh: fresh,
            warnings: warnings,
          );
      final file = File('$out/$output');
      if (await file.exists()) {
        final there = await file.readAsBytes();
        if (CookedModel.stampOf(there) == stamp) return done(there, fresh: true);
      }
      final result = await cookModel(
        bytes,
        name: path,
        fetch: (uri) async => files[uri] ?? await File('$root/$folder$uri').readAsBytes(),
        settings: settings,
        lodBuilder: ModelLodBuilder.installed,
        compression: compression,
      );
      await ProjectFiles.writeBytes(file.path, result.bytes);
      return done(result.bytes, fresh: false, warnings: result.warnings);
    } on Object catch (error) {
      return ReleaseCookedFile(path, error: '$error');
    }
  }

  Future<ReleaseCookedFile> _repack(String path) async {
    try {
      final bytes = await File('$root/$path').readAsBytes();
      final stamp = cookStamp(bytes, const ModelImportSettings(), compression: compression);
      ReleaseCookedFile done(Uint8List cooked, {required bool fresh, List<String> warnings = const []}) =>
          ReleaseCookedFile(
            path,
            output: path,
            sourceBytes: bytes.length,
            bytes: cooked.length,
            textureBytes: _textureBytes(cooked),
            fresh: fresh,
            warnings: warnings,
          );
      final file = File('$out/$path');
      if (await file.exists()) {
        final there = await file.readAsBytes();
        if (CookedModel.stampOf(there) == stamp) return done(there, fresh: true);
      }
      final result = await repackModel(bytes, name: path, compression: compression);
      await ProjectFiles.writeBytes(file.path, result.bytes);
      return done(result.bytes, fresh: false, warnings: result.warnings);
    } on Object catch (error) {
      return ReleaseCookedFile(path, error: '$error');
    }
  }

  /// Cooks the picture at [path], a material's map, with its import
  /// settings: a colour ([srgb]) or numbers.
  Future<ReleaseCookedFile> map(String path, {required bool srgb}) async {
    final output = Ktx2.cookedOf(path);
    try {
      final bytes = await File('$root/$path').readAsBytes();
      final settings = _textures.settingsOf(path);
      final packed = settings.compression.or(compression), maxSize = settings.maxSize;
      final stamp = textureStamp(bytes, srgb: srgb, compression: packed, maxSize: maxSize);
      ReleaseCookedFile done(Uint8List cooked, {required bool fresh}) {
        final levels = Ktx2.read(cooked, name: path).levels;
        return ReleaseCookedFile(
          path,
          output: output,
          sourceBytes: bytes.length,
          bytes: cooked.length,
          textureBytes: levels.fold(0, (n, l) => n + l.data.length),
          fresh: fresh,
        );
      }

      final file = File('$out/$output');
      if (await file.exists()) {
        final there = await file.readAsBytes();
        if (Ktx2.stampOf(there) == stamp) return done(there, fresh: true);
      }
      final cooked = await cookTexture(bytes, srgb: srgb, compression: packed, maxSize: maxSize);
      await ProjectFiles.writeBytes(file.path, cooked);
      return done(cooked, fresh: false);
    } on Object catch (error) {
      return ReleaseCookedFile(path, error: '$error');
    }
  }

  /// Cooks the sound at [path], a `.wav`, with its import settings. It
  /// ships in its own place.
  Future<ReleaseCookedFile> sound(String path) async {
    try {
      final bytes = await File('$root/$path').readAsBytes();
      final settings = AudioImportSettings.fromJson(
        jsonDecode(await File('$root/${AudioImportSettings.sidecarOf(path)}').readAsString()) as Map<String, dynamic>,
      );
      ReleaseCookedFile done(Uint8List cooked, {required bool fresh}) => ReleaseCookedFile(
        path,
        output: path,
        sourceBytes: bytes.length,
        bytes: cooked.length,
        fresh: fresh,
      );

      final file = File('$out/$path');
      if (await file.exists()) {
        final there = await file.readAsBytes();
        if (WaveFile.stampOf(there) == WaveFile.stampFor(bytes, settings)) return done(there, fresh: true);
      }
      final cooked = WaveFile.cook(bytes, settings);
      await ProjectFiles.writeBytes(file.path, cooked);
      return done(cooked, fresh: false);
    } on Object catch (error) {
      return ReleaseCookedFile(path, error: '$error');
    }
  }

  static int _textureBytes(Uint8List cooked) {
    var n = 0;
    for (final image in CookedModel.read(cooked).images) {
      for (final l in image.levels ?? const <LevelImage>[]) {
        n += l.data.length;
      }
    }
    return n;
  }
}
