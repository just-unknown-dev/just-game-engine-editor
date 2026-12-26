import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:just_editor_core/io.dart';
import 'package:just_editor_core/just_editor_core.dart' show PackageAssetPaths, ProjectFiles;
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart' show BlockCompression, Ktx2, cookTexture;

/// Where a picture is used: a material's map.
typedef TextureUse = ({
  /// The material file.
  String material,

  /// Which of its maps.
  String map,

  /// Whether the map is a colour, not numbers.
  bool srgb,
});

/// Import settings of the pictures 3-D materials use, on disk beside them,
/// and what comes of them in a release.
final class TextureImports {
  /// The settings in the project at [root].
  TextureImports({required String root}) : root = root.replaceAll(r'\', '/');

  /// The project folder.
  final String root;

  File _file(String path) => PackageAssetPaths.of(root).file(path);

  /// Whether [path] is a picture a material may use.
  static bool isPicture(String path) {
    final p = path.toLowerCase();
    return ['.png', '.jpg', '.jpeg', '.webp'].any(p.endsWith);
  }

  /// Whether the settings of the picture at [path] may be written: a
  /// project file, not a package's.
  bool isWritable(String path) =>
      !PackageAssetPaths.isPackageKey(path) && PackageAssetPaths.of(root).isWritable(path);

  /// The settings of the picture at [path]: the file's beside it, or the
  /// defaults when it has none or a damaged one.
  TextureImportSettings settingsOf(String path) {
    final file = _file(TextureImportSettings.sidecarOf(path));
    if (!file.existsSync()) return const TextureImportSettings();
    try {
      return TextureImportSettings.fromJson(
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
      );
    } on Object {
      return const TextureImportSettings();
    }
  }

  /// Writes [settings] beside the picture at [path]. The defaults need no
  /// file: one there goes. Throws an [UnsupportedError] for a picture that
  /// is not [isWritable].
  Future<void> save(String path, TextureImportSettings settings) async {
    if (!isWritable(path)) throw UnsupportedError('$path is not a project file.');
    final file = _file(TextureImportSettings.sidecarOf(path));
    if (settings.isDefault) {
      if (await file.exists()) await file.delete();
      return;
    }
    await ProjectFiles.writeString(
      file.path,
      '${const JsonEncoder.withIndent('  ').convert(settings.toJson())}\n',
    );
  }

  /// The material files of the project that use the picture at [path].
  Future<List<TextureUse>> usesOf(String path) async {
    final assets = Directory('$root/assets');
    if (!await assets.exists()) return const [];
    final uses = <TextureUse>[];
    await for (final f in assets.list(recursive: true, followLinks: false)) {
      if (f is! File) continue;
      final at = f.path.replaceAll(r'\', '/').substring(root.length + 1);
      if (!Material3DFile.isMaterial3DPath(at)) continue;
      try {
        final file = Material3DFile.fromJson(
          jsonDecode(await f.readAsString()) as Map<String, dynamic>,
        );
        for (final (map, name, srgb) in [
          (file.colorMap, 'colour', true),
          (file.emissionMap, 'glow', true),
          (file.normalMap, 'normal', false),
          (file.metalRoughMap, 'metal and roughness', false),
          (file.occlusionMap, 'shade', false),
        ]) {
          if (map == path) uses.add((material: at, map: name, srgb: srgb));
        }
      } on Object {
        // Unreadable: the Problems dock says so.
      }
    }
    return uses..sort((a, b) => a.material.compareTo(b.material));
  }

  /// The picture [encoded] as a release for [platform] ships it with
  /// [settings]: its size there, on the disk and in the GPU's memory, and
  /// its pixels to look at.
  static Future<ShippedTexture> ship(
    Uint8List encoded, {
    required bool srgb,
    required TextureImportSettings settings,
    required TextureCompression platform,
  }) async {
    final file = await cookTexture(
      encoded,
      srgb: srgb,
      compression: settings.compression.or(platform),
      maxSize: settings.maxSize,
    );
    final levels = Ktx2.read(file).levels;
    final top = levels.first;
    return ShippedTexture(
      width: top.width,
      height: top.height,
      fileBytes: file.length,
      gpuBytes: levels.fold(0, (n, l) => n + l.data.length),
      isPacked: top is PackedImage,
      pixels: switch (top) {
        RgbaImage(:final pixels) => pixels,
        PackedImage() => await compute(_unpacked, top),
      },
    );
  }

  static Uint8List _unpacked(PackedImage image) =>
      BlockCompression.decode(image.data, image.width, image.height, image.format);
}

/// A picture as a release ships it.
final class ShippedTexture {
  /// One of [width] by [height].
  const ShippedTexture({
    required this.width,
    required this.height,
    required this.fileBytes,
    required this.gpuBytes,
    required this.isPacked,
    required this.pixels,
  });

  /// Its size in pixels.
  final int width, height;

  /// Its size in the build, before the build packs it, and in the GPU's
  /// memory with its smaller copies.
  final int fileBytes, gpuBytes;

  /// Whether it is packed in blocks. Not one asked for that is too small to
  /// be.
  final bool isPacked;

  /// Its pixels, unpacked again: RGBA.
  final Uint8List pixels;
}
