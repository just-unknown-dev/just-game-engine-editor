import 'dart:typed_data';

import 'package:just_editor_core/io.dart';
import 'package:just_editor_core/just_editor_core.dart' show PackageAssetPaths;
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show NullGpuDevice, rendererNullShaders;

/// The renderer the decal windows draw their previews with: one for the
/// editor, made the first time a window asks (none where there is no GPU —
/// a test, the web), its own so the game's view never waits on it.
final class DecalPreviewRenderer {
  /// The renderer for the project at [root].
  DecalPreviewRenderer({required this.root});

  /// The project folder.
  final String root;

  Future<Renderer3D?>? _renderer;
  Renderer3D? _made;

  /// The renderer, once made; null without a GPU.
  Future<Renderer3D?> renderer() => _renderer ??= () async {
    final device = createGpuDevice();
    if (device == null) return null;
    final renderer = await Renderer3D.create(device);
    // The built-in decals made now, not when the first is laid.
    renderer.warmDecals();
    return _made = renderer;
  }();

  /// The renderer if it has been made: what a frame draws with.
  Renderer3D? get made => _made;

  /// The bytes of the project file (or package asset) at [path].
  Future<Uint8List> readProjectFile(String path) =>
      File(PackageAssetPaths.of(root).absolute(path)).readAsBytes();

  static Future<Renderer3D>? _counting;

  /// A renderer on a device that draws nothing: what a window without a GPU
  /// lays its decals with, so their numbers still count.
  static Future<Renderer3D> counting() => _counting ??= () async {
    final renderer = await Renderer3D.create(
      NullGpuDevice(shaders: rendererNullShaders, record: false),
    );
    renderer.uploader.decodeTextures = false;
    return renderer;
  }();
}
