import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_editor_core/io.dart';
import 'package:just_game_engine/just_game_engine.dart' as jge;
import 'package:just_game_engine/just_game_engine_3d.dart' as g3;
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show GpuSurface, PostSettings3D;

import '../level_designer/state/designer_bounds.dart';
import 'pubspec_assets.dart';

/// What a bake made.
final class WorldMapBake {
  /// [file] at [path], and how long it took.
  const WorldMapBake(this.path, this.file, this.took);

  /// The map's file, a project path.
  final String path;

  /// What is in it.
  final jge.WorldMapFile file;

  /// How long it took.
  final Duration took;

  /// How many tiles have a picture.
  int get tiles => file.columns * file.rows - file.missing.length;

  @override
  String toString() =>
      '$tiles ${tiles == 1 ? 'tile' : 'tiles'}, '
      '${file.width.round()} by ${file.height.round()}, '
      'in ${(took.inMilliseconds / 1000).toStringAsFixed(1)} s';
}

/// Takes a level's picture from above and writes it as a map: tiles, a
/// small picture of all of it, and the `*.worldmap.json` that says where
/// they are.
///
/// The level is drawn as it stands in the editor, by the renderer the game
/// uses: 3-D ones by daylight as set, without sky, fog, rain and lens
/// effects. What moves by itself is left out (see
/// [jge.WorldMapComponent]).
final class WorldMapBaker {
  /// Bakes the level open in [scope].
  WorldMapBaker(this.scope);

  /// What is edited.
  final EditorScope scope;

  /// Where maps go; flat, so the game lists one folder.
  static const String folder = 'assets/maps';

  /// Pixels to a tile's side.
  static const int tilePixels = 512;

  /// The most pixels to a side of the small picture of all of it.
  static const int overviewPixels = 1024;

  /// The most tiles a map can have.
  static const int mostTiles = 1024;

  /// How far a bake has come, 0 to 1; null while none runs.
  static final ValueNotifier<double?> progress = ValueNotifier(null);

  /// The path of the map of the level called [scene].
  static String pathFor(String scene) =>
      '$folder/${_nameOf(scene)}${jge.WorldMapFile.ending}';

  static String _nameOf(String scene) => scene
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9_]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');

  jge.World get _world => scope.world;

  bool get _flat => jge.MapSpace(_world).isFlat;

  /// Whether [entity] is on the map: it stands there for good.
  static bool isOnMap(jge.Entity entity) {
    for (jge.Entity? e = entity; e != null; e = _parentOf(e)) {
      if (!e.isActive ||
          e.hasComponent<jge.CharacterBody2DComponent>() ||
          e.hasComponent<g3.CharacterBody3DComponent>() ||
          e.hasComponent<jge.BehaviorTreeComponent>() ||
          e.hasComponent<jge.MapMarkerComponent>() ||
          e.hasComponent<jge.SpawnComponent>() ||
          _moves(e) ||
          (e.getComponent<jge.TagComponent>()?.has(
                jge.WorldMapComponent.offMapTag,
              ) ??
              false) ||
          (e.getComponent<jge.TagComponent>()?.has(jge.EngineTags.player) ??
              false)) {
        return false;
      }
    }
    return true;
  }

  static jge.Entity? _parentOf(jge.Entity e) {
    final parent = e.getComponent<jge.ParentComponent>()?.parentId;
    return parent == null ? null : e.world?.getEntity(parent);
  }

  static bool _moves(jge.Entity e) =>
      e.getComponent<jge.RigidBody2DComponent>()?.bodyType ==
          jge.Body2DType.dynamic ||
      e.getComponent<g3.RigidBody3DComponent>()?.bodyType ==
          g3.Body3DType.dynamic;

  /// What [level] takes in of the open level, as a part of the map; null
  /// when there is nothing.
  ui.Rect? areaOf(jge.WorldMapComponent level) {
    if (level.width > 0 && level.height > 0) {
      return ui.Rect.fromCenter(
        center: ui.Offset(
          level.centerX,
          _flat ? level.centerY : -level.centerY,
        ),
        width: level.width,
        height: level.height,
      );
    }
    ui.Rect? all;
    void add(ui.Rect r) {
      if (!r.isFinite) return;
      all = all?.expandToInclude(r) ?? r;
    }

    if (_flat) {
      for (final entity in _world.query([jge.TransformComponent])) {
        if (!isOnMap(entity)) continue;
        final bounds = entity.hasComponent<jge.LevelMapComponent>()
            ? DesignerBounds.pieceBounds(entity)
            : DesignerBounds.of(entity);
        if (bounds != null) add(bounds);
      }
    } else {
      final spatial = _graphics?.sceneRenderer.spatial;
      if (spatial == null) return null;
      for (final entity in _world.query([jge.TransformComponent])) {
        if (!isOnMap(entity)) continue;
        final b = spatial.boundsOf(entity);
        if (b == null) continue;
        add(ui.Rect.fromLTRB(b.min.x, -b.max.z, b.max.x, -b.min.z));
      }
    }
    return all;
  }

  g3.Graphics3D? get _graphics {
    final graphics = scope.engine?.graphics3D;
    return graphics != null && graphics.isStarted ? graphics : null;
  }

  /// Has the 3-D renderer look at the level as it is now, its models read.
  Future<void> _ready() async {
    if (_flat) return;
    final graphics = _graphics;
    if (graphics == null) {
      throw StateError('The level is a 3-D one, and no 3-D graphics run.');
    }
    final paths = {
      for (final e in _world.query([g3.ModelComponent]))
        e.getComponent<g3.ModelComponent>()!.model,
    }..remove('');
    for (final path in paths) {
      try {
        await graphics.models.load(path);
      } on Object catch (error) {
        debugPrint('World map: $path cannot be read: $error');
      }
    }
    final camera = jge.OutputCamera(viewportSize: const ui.Size.square(8));
    final view = jge.FrameView()..update(camera, camera.viewportSize);
    graphics.sceneRenderer.update(view);
    // The light of a real sky, and what it reflects, come a moment after they
    // are first asked for: half the tiles would have another.
    final scene = graphics.sceneRenderer.scene, env = scene.environment;
    if (_world.query([g3.TimeOfDayComponent]).isEmpty &&
        !env.atmosphere.enabled) {
      return;
    }
    await graphics.renderer.prepareWorld(haze: env.atmosphere.haze);
    for (var i = 0, same = 0; i < 60 && same < 5; i++) {
      final was = (env.map, env.ambientSky, scene.sun.intensity);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      graphics.sceneRenderer.update(view);
      final now = (env.map, env.ambientSky, scene.sun.intensity);
      same = now == was ? same + 1 : 0;
    }
  }

  /// Bakes the level as [level] says and writes the map at its path, or at
  /// one named after [scene] when it has none. Throws a [StateError] that
  /// says why when it cannot.
  Future<WorldMapBake> bake(
    jge.WorldMapComponent level, {
    required String scene,
    ui.Color backdrop = const ui.Color(0xFF1B2026),
  }) async {
    if (progress.value != null) throw StateError('A map is being baked.');
    final clock = Stopwatch()..start();
    progress.value = 0;
    try {
      await _ready();
      final area = areaOf(level);
      if (area == null || area.isEmpty) {
        throw StateError('There is nothing in the level to show on a map.');
      }
      final flat = _flat;
      final detail = level.detail > 0
          ? level.detail
          : math.min(flat ? 1.0 : 2.0, 4096 / area.longestSide);
      final tileSize = tilePixels / detail;
      final columns = math.max(1, (area.width / tileSize - 1e-6).ceil());
      final rows = math.max(1, (area.height / tileSize - 1e-6).ceil());
      if (columns * rows > mostTiles) {
        throw StateError(
          'It would have $columns by $rows tiles. Give it a smaller part of '
          'the level, or fewer pixels a unit.',
        );
      }
      // What there is, in the middle of the tiles.
      final left = area.center.dx - columns * tileSize / 2;
      final top = area.center.dy - rows * tileSize / 2;

      final path = level.map.isEmpty ? pathFor(scene) : level.map;
      final tiles = path.substring(
        0,
        path.length - jge.WorldMapFile.ending.length,
      );
      final written = <String>{};
      Future<void> write(String path, Uint8List bytes) async {
        final file = File('${scope.projectRoot}/$path');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes, flush: true);
        written.add(path);
      }

      final take = flat
          ? _Flat(this, backdrop)
          : _Solid(this, _graphics!, ceiling: level.ceiling);
      final small = math.min(
        1.0,
        overviewPixels / (math.max(columns, rows) * tilePixels),
      );
      final side = tilePixels * small;
      final pieces = <(ui.Offset, ui.Image)>[];
      final missing = <String>[];
      final String background;
      try {
        // What it looks like where there is nothing.
        final nothing = await take.empty();
        background = _hex(flat ? backdrop : nothing);
        for (var row = 0; row < rows; row++) {
          for (var column = 0; column < columns; column++) {
            final part = ui.Rect.fromLTWH(
              left + column * tileSize,
              top + row * tileSize,
              tileSize,
              tileSize,
            );
            final image = await take.picture(part, tilePixels);
            try {
              final raw = (await image.toByteData())!;
              if (_isAll(raw, nothing)) {
                missing.add('${column}_$row');
              } else {
                final png = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                await write(
                  '${tiles}_${column}_$row.png',
                  png!.buffer.asUint8List(),
                );
                pieces.add((
                  ui.Offset(column * side, row * side),
                  await _smaller(image, side.ceil()),
                ));
              }
            } finally {
              image.dispose();
            }
            progress.value = (row * columns + column + 1) / (columns * rows);
          }
        }
      } finally {
        take.done();
      }
      final overview = '${tiles}_all.png';
      await write(
        overview,
        await _together(
          pieces,
          ui.Size(columns * side, rows * side),
          side,
          flat ? backdrop : _color(background),
        ),
      );
      final file = jge.WorldMapFile(
        left: left,
        top: top,
        tileSize: tileSize,
        columns: columns,
        rows: rows,
        pixels: tilePixels,
        tiles: tiles,
        overview: overview,
        missing: missing,
        background: background,
      );
      await write(path, Uint8List.fromList(file.encode().codeUnits));
      await _sweep(tiles, written);
      await PubspecAssets.ensure(
        scope.projectRoot,
        path.substring(0, path.lastIndexOf('/') + 1),
      );
      return WorldMapBake(path, file, clock.elapsed);
    } finally {
      progress.value = null;
    }
  }

  /// Takes away the tiles an earlier, larger bake left.
  Future<void> _sweep(String tiles, Set<String> written) async {
    final folder = Directory(
      '${scope.projectRoot}/${tiles.substring(0, tiles.lastIndexOf('/'))}',
    );
    final name = tiles.substring(tiles.lastIndexOf('/') + 1);
    final tile = RegExp('^${RegExp.escape(name)}_\\d+_\\d+\\.png\$');
    await for (final file in folder.list()) {
      if (file is! File) continue;
      final own = file.uri.pathSegments.last;
      if (!tile.hasMatch(own)) continue;
      if (written.contains(
        '${tiles.substring(0, tiles.lastIndexOf('/'))}/$own',
      )) {
        continue;
      }
      await file.delete();
    }
  }

  static bool _isAll(ByteData raw, ui.Color color) {
    final r = (color.r * 255).round(), g = (color.g * 255).round();
    final b = (color.b * 255).round(), a = (color.a * 255).round();
    bool near(int x, int y) => (x - y).abs() <= 1;
    for (var i = 0; i < raw.lengthInBytes; i += 4) {
      if (!near(raw.getUint8(i + 3), a)) return false;
      if (a == 0) continue;
      if (!near(raw.getUint8(i), r) ||
          !near(raw.getUint8(i + 1), g) ||
          !near(raw.getUint8(i + 2), b)) {
        return false;
      }
    }
    return true;
  }

  static String _hex(ui.Color c) {
    String two(double v) =>
        (v * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    return '#${two(c.r)}${two(c.g)}${two(c.b)}'.toUpperCase();
  }

  static ui.Color _color(String hex) =>
      ui.Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));

  static Future<ui.Image> _smaller(ui.Image image, int side) async {
    if (side >= image.width) return image.clone();
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      image,
      ui.Offset.zero & ui.Size(image.width.toDouble(), image.height.toDouble()),
      ui.Offset.zero & ui.Size.square(side.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(side, side);
    } finally {
      picture.dispose();
    }
  }

  static Future<Uint8List> _together(
    List<(ui.Offset, ui.Image)> pieces,
    ui.Size size,
    double side,
    ui.Color background,
  ) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..drawColor(background, ui.BlendMode.src);
    for (final (at, image) in pieces) {
      canvas.drawImageRect(
        image,
        ui.Offset.zero &
            ui.Size(image.width.toDouble(), image.height.toDouble()),
        at & ui.Size.square(side),
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(size.width.ceil(), size.height.ceil());
    picture.dispose();
    for (final (_, piece) in pieces) {
      piece.dispose();
    }
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      return png!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }
}

/// Takes pictures of parts of a level.
abstract class _Camera {
  /// The colour of a picture with nothing on it.
  Future<ui.Color> empty();

  /// The picture of [part] of the map, [pixels] square.
  Future<ui.Image> picture(ui.Rect part, int pixels);

  void done() {}
}

/// A 2-D level's: what the world draws, through the game's camera for a
/// moment.
final class _Flat extends _Camera {
  _Flat(this.baker, this.backdrop);

  final WorldMapBaker baker;
  final ui.Color backdrop;

  @override
  Future<ui.Color> empty() async => const ui.Color(0x00000000);

  @override
  Future<ui.Image> picture(ui.Rect part, int pixels) async {
    final engine = baker.scope.engine;
    final render = baker._world.getSystem<jge.RenderSystem>();
    if (engine == null || render == null) {
      throw StateError('Nothing draws this level: it has no render system.');
    }
    final camera = engine.camera.mainCamera;
    final before = camera.state, size = camera.viewportSize;
    final view = ui.Size.square(pixels.toDouble());
    final shown = render.shouldRender;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder, ui.Offset.zero & view);
    try {
      render.shouldRender = WorldMapBaker.isOnMap;
      camera
        ..position = part.center
        ..zoom = pixels / part.width
        ..rotation = 0
        ..viewportSize = view;
      render.render(canvas, view);
    } finally {
      render.shouldRender = shown;
      camera
        ..apply(before)
        ..viewportSize = size;
    }
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(pixels, pixels);
    } finally {
      picture.dispose();
    }
  }
}

/// A 3-D level's: drawn once more by the game's renderer, looking straight
/// down.
final class _Solid extends _Camera {
  _Solid(this.baker, this.graphics, {double ceiling = 0}) {
    _aids
      ..drawFilter = ((e) => _shown && WorldMapBaker.isOnMap(e))
      ..sliceY = ceiling == 0 ? null : -ceiling;
    var up = 0.0, down = 0.0;
    final spatial = graphics.sceneRenderer.spatial;
    for (final e in baker._world.query([jge.TransformComponent])) {
      final b = spatial.boundsOf(e);
      if (b == null || !b.min.y.isFinite || !b.max.y.isFinite) continue;
      up = math.min(up, b.min.y);
      down = math.max(down, b.max.y);
    }
    _camera
      ..position = ui.Offset(0, up - 10)
      ..pitch = -math.pi / 2
      ..lens = jge.CameraLens.orthographic(near: 1, far: down - up + 20);
    _height = up - 10;
  }

  final WorldMapBaker baker;
  final g3.Graphics3D graphics;
  final g3.SceneEditorAids _aids = g3.SceneEditorAids();
  final jge.OutputCamera _camera = jge.OutputCamera();
  final jge.FrameView _view = jge.FrameView();
  late final GpuSurface _surface = graphics.renderer.device.createSurface(1, 1);
  late final double _height;
  bool _shown = true;

  @override
  Future<ui.Color> empty() async {
    _shown = false;
    try {
      final image = await picture(const ui.Rect.fromLTWH(0, 0, 8, 8), 8);
      final raw = (await image.toByteData())!;
      image.dispose();
      return ui.Color.fromARGB(
        raw.getUint8(3),
        raw.getUint8(0),
        raw.getUint8(1),
        raw.getUint8(2),
      );
    } finally {
      _shown = true;
    }
  }

  @override
  Future<ui.Image> picture(ui.Rect part, int pixels) async {
    final scene = graphics.sceneRenderer, renderer = graphics.renderer;
    // The editor's own pictures come first.
    for (var i = 0; renderer.isBusy && i < 600; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    // Upwards on the map is +z, and so it is for a camera that looks down.
    _camera
      ..position = ui.Offset(part.center.dx, _height)
      ..z = -part.center.dy
      ..zoom = pixels / part.width
      ..viewportSize = ui.Size.square(pixels.toDouble());
    _view.update(_camera, _camera.viewportSize);

    final aids = scene.aids, ratio = scene.pixelRatio;
    final scale = scene.renderScale, temporal = renderer.temporal.enabled;
    final cull = renderer.occlusionSettings.enabled;
    final Future<bool> drawn;
    try {
      scene
        ..aids = _aids
        ..pixelRatio = 1
        ..renderScale = 1;
      renderer.temporal.enabled = false;
      renderer.occlusionSettings.enabled = false;
      scene.update(_view);
      scene.view
        ..width = pixels
        ..height = pixels
        ..sceneScale = 1
        ..viewmodelProjection = null
        ..post = _plain(scene.view.post)
        // Lit as seen from far up: the light on a floor is then the same in
        // every tile, and what is only there near the eye (the sun's
        // shadows, grass) is in none.
        ..cameraPosition.y -= 20000;
      final env = scene.scene.environment;
      final sky = env.sky, skybox = env.skybox, fog = env.fogDensity;
      final rain = env.precipitation.amount;
      final air = env.atmosphere.enabled;
      final clouds = env.clouds.cover;
      env
        ..sky = false
        ..skybox = false
        ..fogDensity = 0
        ..precipitation.amount = 0
        ..atmosphere.enabled = false
        ..clouds.cover = 0;
      scene.scene
        ..particles.clear()
        ..ribbons.clear()
        ..particleMeshes.clear();
      try {
        drawn = renderer.render(scene.scene, scene.view, _surface);
      } finally {
        env
          ..sky = sky
          ..skybox = skybox
          ..fogDensity = fog
          ..precipitation.amount = rain
          ..atmosphere.enabled = air
          ..clouds.cover = clouds;
      }
    } finally {
      renderer.temporal.enabled = temporal;
      renderer.occlusionSettings.enabled = cull;
      renderer
        ..viewMode = g3.Render3DViewMode.lit
        ..clipPlane = null;
      scene
        ..aids = aids
        ..pixelRatio = ratio
        ..renderScale = scale;
    }
    if (!await drawn) throw StateError('The graphics card drew nothing.');
    return _surface.image ??
        (throw StateError('The graphics card gave no picture.'));
  }

  final PostSettings3D _post = PostSettings3D();

  /// The level's colours, without what a lens does.
  PostSettings3D _plain(PostSettings3D? from) {
    if (from != null) _post.copyFrom(from);
    return _post
      ..autoExposure = false
      ..vignette = 0
      ..grain = 0
      ..focusBlur = 0
      ..motionBlur = 0;
  }
}
