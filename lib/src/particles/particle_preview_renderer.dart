import 'dart:typed_data';

import 'package:just_editor_core/io.dart';
import 'package:just_editor_core/just_editor_core.dart' show PackageAssetPaths;
import 'package:just_game_engine/just_game_engine_3d.dart';

/// The renderer the particle windows draw their previews with: one for the
/// editor, made the first time a window asks (none where there is no GPU —
/// a test, the web), its own so the game's view never waits on it.
///
/// It keeps what every preview shares: the project images effects are
/// drawn with ([textures]), the meshes mesh particles are drawn as
/// ([meshes]) and a floor to light.
final class ParticlePreviewRenderer {
  /// The renderer for the project at [root].
  ParticlePreviewRenderer({required this.root});

  /// The project folder.
  final String root;

  Future<Renderer3D?>? _renderer;
  Renderer3D? _made;

  /// The renderer, once made; null without a GPU.
  Future<Renderer3D?> renderer() => _renderer ??= () async {
    final device = createGpuDevice();
    if (device == null) return null;
    final renderer = await Renderer3D.create(device);
    // Particles cast no shadows; the floor needs none.
    renderer.shadows.enabled = false;
    renderer.warmParticles();
    return _made = renderer;
  }();

  /// The renderer if it has been made: what a frame draws with.
  Renderer3D? get made => _made;

  /// The project images effects name ([ParticleRenderSpec.texture]), as
  /// textures; null until the renderer is made.
  ParticleTextures3D? get textures {
    final r = _made;
    if (r == null) return null;
    return _textures ??= ParticleTextures3D(r.device, readProjectFile);
  }

  ParticleTextures3D? _textures;

  /// The meshes mesh particles are drawn as ([ParticleRenderSpec.mesh]): the
  /// built-in ones, and project models' read from their files; null until
  /// the renderer is made.
  ParticleMeshes3D? get meshes {
    final r = _made;
    if (r == null) return null;
    return _meshes ??= ParticleMeshes3D(
      r.uploader,
      loadModel: (path) async {
        final folder = path.contains('/')
            ? path.substring(0, path.lastIndexOf('/') + 1)
            : '';
        final data = await loadModelData(
          await readProjectFile(path),
          name: path,
          fetch: (uri) => readProjectFile('$folder$uri'),
        );
        return r.uploader.upload(data);
      },
    );
  }

  ParticleMeshes3D? _meshes;

  /// The bytes of the project file (or package asset) at [path].
  Future<Uint8List> readProjectFile(String path) =>
      File(PackageAssetPaths.of(root).absolute(path)).readAsBytes();

  GpuPrimitive? _floorMesh;
  GpuMaterial? _floorMaterial;

  /// A floor a metre square, lit by what an effect gives off, drawn
  /// [instance]; null without a renderer.
  MeshInstance? floor() {
    final r = _made;
    if (r == null) return null;
    final mesh = _floorMesh ??= r.uploader.uploadPrimitive(
      Plane3DComponent(
        width: 1,
        depth: 1,
      ).buildMesh(Shape3DUv.natural).toPrimitive(),
    );
    final material = _floorMaterial ??= r.uploader.material(
      Material3DLibrary.dataOf(
        const Material3DFile(color: 0xFF3A3D42, roughness: 0.9),
      ),
    );
    return MeshInstance(mesh, material, Matrix4.identity())
      ..castShadows = false;
  }

  /// A project image or model changed: drawn from the file again.
  void forget(String path) {
    _textures?.reload(path);
    _meshes?.reload(path);
  }
}
