import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:just_editor_core/just_editor_core.dart' show RayTriangles;
import 'package:just_game_engine/just_game_engine.dart'
    show
        ContextMovingBodies3D,
        Entity,
        ModelGeometry,
        MovingBodies3D,
        Ray3D,
        World;
import 'package:just_game_engine/just_game_engine_3d.dart';

/// The surfaces the decal window lays decals on: a wall, the floor, a box
/// turned to show a corner, a column and a ball to show wrapping, and a box
/// sliding to and fro to show riding along.
enum DecalStagePart {
  /// The wall at the back.
  wall('Wall'),

  /// The floor.
  floor('Floor'),

  /// A box turned so an edge faces the view: a decal wraps round it.
  corner('Corner'),

  /// A column.
  cylinder('Column'),

  /// A ball.
  sphere('Ball'),

  /// A box sliding to and fro: what is laid on it rides along.
  mover('Moving box');

  const DecalStagePart(this.label);

  /// Its name in the editor.
  final String label;
}

/// How the decal window's stage is lit.
enum DecalLighting {
  /// A soft sun from the front and above: what a decal looks like.
  studio('Studio', 'A soft sun from the front and above'),

  /// The sun high overhead, bright.
  noon('Noon', 'The sun high overhead'),

  /// The sun low across the wall and the floor: relief and normal maps
  /// show.
  grazing('Grazing', 'The sun low across the surfaces: relief shows'),

  /// Dark, with a warm lamp by the wall: how a decal takes a nearby light.
  night('Night', 'Dark, with a lamp near the wall');

  const DecalLighting(this.label, this.detail);

  /// Its name in the editor.
  final String label;

  /// A line on what it shows.
  final String detail;

  /// Lights [scene] this way (its sun, ambient and lamps).
  void apply(Render3DScene scene) {
    final env = scene.environment
      ..sky = false
      ..skybox = false
      ..fogDensity = 0;
    final sun = scene.sun..enabled = true;
    scene.lights.clear();
    switch (this) {
      case studio:
        sun
          ..direction.setValues(0.35, 1, 0.6)
          ..intensity = 2.6
          ..color = (1, 0.97, 0.92);
        env
          ..ambientSky = (0.34, 0.37, 0.44)
          ..ambientGround = (0.16, 0.15, 0.14)
          ..exposure = 1;
      case noon:
        sun
          ..direction.setValues(0.1, 1, 0.12)
          ..intensity = 3.4
          ..color = (1, 1, 0.97);
        env
          ..ambientSky = (0.42, 0.48, 0.58)
          ..ambientGround = (0.2, 0.18, 0.16)
          ..exposure = 1;
      case grazing:
        sun
          ..direction.setValues(0.92, 0.32, 0.22)
          ..intensity = 3.2
          ..color = (1, 0.9, 0.78);
        env
          ..ambientSky = (0.14, 0.16, 0.2)
          ..ambientGround = (0.06, 0.06, 0.06)
          ..exposure = 1;
      case night:
        sun
          ..direction.setValues(-0.3, 1, 0.5)
          ..intensity = 0.25
          ..color = (0.6, 0.7, 1);
        env
          ..ambientSky = (0.05, 0.06, 0.09)
          ..ambientGround = (0.02, 0.02, 0.03)
          ..exposure = 1.2;
        scene.lights.add(
          Punctual3DLight(
            kind: Light3DKind.point,
            position: Vector3(0.3, -1.7, 1.35),
            color: (1, 0.78, 0.5),
            intensity: 7,
            range: 5,
          ),
        );
    }
    sun.direction.normalize();
  }
}

/// How many decals the preview keeps, as a device of that class would.
enum DecalPreviewQuality {
  /// Lower-end phones and the web ([DecalQuality3D.low]).
  low('Low', DecalQuality3D.low),

  /// Most phones ([DecalQuality3D.medium]).
  medium('Medium', DecalQuality3D.medium),

  /// Desktops and consoles ([DecalQuality3D.high]).
  high('High', DecalQuality3D.high);

  const DecalPreviewQuality(this.label, this.quality);

  /// Its name in the editor.
  final String label;

  /// What the engine keeps at it.
  final DecalQuality3D quality;
}

/// A place a decal was laid in the preview, on one of its surfaces in that
/// surface's own space: laid again there after an edit, and where a moving
/// surface has taken it.
final class _Placement {
  _Placement(this.surface, this.point, this.normal);

  final _Surface surface;
  final Vector3 point, normal;
  Decal3D? decal;
}

/// One of the stage's surfaces: its shape's triangles (for picking), the
/// mesh drawn, and the entity the decals are told it belongs to.
final class _Surface {
  _Surface(this.part, this.geometry, this.entity, this.instance, this.home);

  final DecalStagePart part;
  final ModelGeometry geometry;
  final Entity entity;
  final MeshInstance instance;
  final Matrix4 home;
}

/// The moving box moves; nothing else on the stage does.
final class _Moving implements MovingBodies3D {
  _Moving(this.entity);
  final Entity entity;

  @override
  bool moves(Entity entity) => identical(entity, this.entity);
}

/// What the decal window's preview runs: the engine's own [Decals3D]
/// laying the decal being edited (through [DecalFiles3D.preview]) on a
/// stage of test surfaces ([DecalStagePart]).
///
/// A click lays one where it lands ([layAlong]); an edit lays every decal
/// laid so far again, as it was (the same sizes, turns and variants: the
/// decals' random numbers start again from [seed]), since a laid decal is
/// cut once. Nothing is built a frame unless something changed: the
/// moving box's decals ride on its mesh, and [Decals3D.writeScene] builds
/// a mesh only when a decal is laid or goes, or a fade moves a step.
final class DecalPreview {
  /// The preview of the decal at [path] (its key in [files]); images are
  /// read through [read].
  DecalPreview({
    required this.path,
    Future<Uint8List> Function(String path)? read,
  }) : files = DecalFiles3D(read ?? _unread);

  static Future<Uint8List> _unread(String path) =>
      Future.error(StateError('The preview reads no files: $path'));

  /// The decal's path: what it is known by in [files].
  final String path;

  /// Where the decal is read from: always the edited file
  /// ([DecalFiles3D.preview]); its images from the project.
  final DecalFiles3D files;

  /// Where the decals' random numbers start, each time they are laid
  /// again.
  static const int seed = 0x5EED;

  /// How far the moving box slides either side of its middle, metres.
  static const double moverReach = 1.0;

  /// Seconds the moving box takes to slide there and back.
  static const double moverPeriod = 4.0;

  Decals3D? _decals;
  final World _world = World();
  final List<_Surface> _surfaces = [];
  final List<_Placement> _placed = [];
  DecalFile _file = const DecalFile();
  DecalPreviewQuality _quality = DecalPreviewQuality.high;
  double _clock = 0;
  int _relays = 0;
  bool _laying = false;
  double _layMs = 0;
  final Stopwatch _watch = Stopwatch();
  final Matrix4 _moverAt = Matrix4.identity();

  /// Whether the box slides (it stays where it is when not).
  bool moving = true;

  /// The decals, once [attach] has made them.
  Decals3D? get decals => _decals;

  /// Whether [attach] has been called.
  bool get attached => _decals != null;

  /// The file it lays.
  DecalFile get file => _file;

  /// How many decals it keeps.
  DecalPreviewQuality get quality => _quality;

  /// The stage's meshes, as drawn now.
  Iterable<MeshInstance> get instances => _surfaces.map((s) => s.instance);

  /// Makes the stage and the decals with [renderer]'s uploader — its GPU's,
  /// or a device that draws nothing (the numbers still count) — the
  /// built-in decals drawn with [textures] when given.
  void attach(
    Renderer3D renderer, {
    (GpuTexture, GpuTexture, GpuTexture) Function()? textures,
    Future<Uint8List> Function(String path)? readShapeTexture,
  }) {
    if (_decals != null) return;
    final shapes = Graphics3DShapes(
      renderer.uploader,
      readShapeTexture ?? _unread,
    );
    for (final (part, shape, at) in _layout()) {
      final mesh = shapes.meshFor(shape, Vector3(1, 1, 1))!;
      final instance = MeshInstance(mesh, shapes.materialFor(shape), at);
      final entity = _world.createEntity(name: part.name);
      _surfaces.add(
        _Surface(
          part,
          shape.buildMesh().geometry,
          entity,
          instance,
          Matrix4.copy(at),
        ),
      );
    }
    _world.context.movingBodies3D = _Moving(
      _surface(DecalStagePart.mover).entity,
    );
    _decals = Decals3D(
      files: files,
      uploader: renderer.uploader,
      textures: textures,
      quality: _quality.quality,
      seed: seed,
    )..world = _world;
    _placeMover();
    if (_shown) relay();
  }

  bool _shown = false;

  _Surface _surface(DecalStagePart part) =>
      _surfaces.firstWhere((s) => s.part == part);

  // The stage: up is -Y, the floor's top at 0, the wall's face at z = 2.
  static List<(DecalStagePart, Primitive3DComponent, Matrix4)> _layout() {
    Matrix4 at(double x, double y, double z, {double turn = 0}) =>
        Matrix4.translationValues(x, y, z)..rotateY(turn);
    return [
      (
        DecalStagePart.wall,
        Cube3DComponent(
          width: 7,
          height: 2.6,
          depth: 0.2,
          color: const Color(0xFFB9B3A8),
          roughness: 0.9,
        ),
        at(0, -1.3, 2.1),
      ),
      (
        DecalStagePart.floor,
        Cube3DComponent(
          width: 7,
          height: 0.2,
          depth: 4.4,
          color: const Color(0xFF8E8982),
          roughness: 0.95,
        ),
        at(0, 0.1, 0),
      ),
      (
        DecalStagePart.corner,
        Cube3DComponent(
          width: 0.9,
          height: 1.1,
          depth: 0.9,
          color: const Color(0xFFA8A296),
          roughness: 0.85,
        ),
        at(-1.55, -0.55, 0.9, turn: math.pi / 4),
      ),
      (
        DecalStagePart.cylinder,
        Cylinder3DComponent(
          radius: 0.32,
          height: 1.7,
          color: const Color(0xFF9DA5AD),
          metallic: 0.4,
          roughness: 0.5,
        ),
        at(1.6, -0.85, 1.15),
      ),
      (
        DecalStagePart.sphere,
        Sphere3DComponent(radius: 0.42, color: const Color(0xFFCAC3B7)),
        at(0.45, -0.42, 1.2),
      ),
      (
        DecalStagePart.mover,
        Cube3DComponent(
          width: 0.6,
          height: 0.6,
          depth: 0.6,
          color: const Color(0xFF6E8298),
          roughness: 0.6,
        ),
        at(-0.2, -0.3, -0.5),
      ),
    ];
  }

  // ── The decal ────────────────────────────────────────────────────────

  /// Lays [file] in place of what was laid: every decal laid so far, laid
  /// again with it.
  void show(DecalFile file) {
    _file = file;
    _shown = true;
    files.preview(path, file);
    relay();
  }

  /// Lays every decal laid so far again, as it was: the file changed.
  void relay() {
    final decals = _decals;
    if (decals == null) return;
    _placed.removeWhere((p) => p.decal != null && !p.decal!.isAlive);
    decals.clear(seed: seed);
    for (final p in _placed) {
      _lay(p);
    }
    _relays++;
  }

  /// Keeps as many decals as [quality] does.
  void setQuality(DecalPreviewQuality quality) {
    _quality = quality;
    _decals?.quality = quality.quality;
    relay();
  }

  /// Takes every decal away.
  void clear() {
    _placed.clear();
    _decals?.clear(seed: seed);
  }

  /// Where [ray] first meets the stage: the surface, the point and the
  /// surface's facing there (towards the ray's start); null when it meets
  /// nothing.
  ({DecalStagePart part, Vector3 point, Vector3 normal})? hit(Ray3D ray) {
    final s = _hit(ray);
    if (s == null) return null;
    return (part: s.$1.part, point: s.$2, normal: s.$3);
  }

  (_Surface, Vector3, Vector3)? _hit(Ray3D ray) {
    (_Surface, Vector3, Vector3)? best;
    var bestT = double.infinity;
    for (final s in _surfaces) {
      final h = RayTriangles.nearestPlaced(s.geometry, s.instance.world, ray);
      if (h == null || h.t >= bestT) continue;
      bestT = h.t;
      final at = Vector3.zero();
      ray.atInto(h.t, at);
      best = (s, at, h.normal);
    }
    return best;
  }

  /// Lays a decal where [ray] first meets the stage; whether it met it.
  bool layAlong(Ray3D ray) {
    final found = _hit(ray);
    if (found == null || _decals == null) return false;
    final (surface, at, normal) = found;
    _placeOn(surface, at, normal);
    return true;
  }

  /// Lays a decal at [point] facing [normal] on [part] (world space), as a
  /// click there would: for tests and pictures.
  void layOn(DecalStagePart part, Vector3 point, Vector3 normal) {
    if (_decals == null) return;
    _placeOn(_surface(part), point, normal);
  }

  /// Lays a decal where the ray from [from] along [direction] first meets
  /// the stage, as a click would; whether it met it.
  bool layToward(Vector3 from, Vector3 direction) =>
      layAlong(Ray3D.originDirection(from, direction));

  void _placeOn(_Surface surface, Vector3 at, Vector3 normal) {
    final inverse = Matrix4.copy(surface.instance.world)..invert();
    final point = Vector3.zero(), facing = Vector3.zero();
    inverse
      ..transformPointInto(at, point)
      ..transformDirectionInto(normal, facing);
    final p = _Placement(surface, point, facing..normalize());
    _placed.add(p);
    _lay(p);
  }

  void _lay(_Placement p) {
    final world = p.surface.instance.world;
    final at = Vector3.zero(), normal = Vector3.zero();
    world
      ..transformPointInto(p.point, at)
      ..transformDirectionInto(p.normal, normal);
    p.decal = _decals!.place(path, at: at, normal: normal..normalize());
    _laying = true;
  }

  // ── Running ──────────────────────────────────────────────────────────

  /// [dt] seconds on: the decals age (fade in, out, go), the box slides.
  /// Whether the box moved.
  bool step(double dt) {
    _decals?.step(dt);
    if (!moving || dt <= 0) return false;
    _clock += dt;
    _placeMover();
    return true;
  }

  void _placeMover() {
    if (_surfaces.isEmpty) return;
    final mover = _surface(DecalStagePart.mover);
    final x = math.sin(_clock * 2 * math.pi / moverPeriod) * moverReach;
    _moverAt
      ..setFrom(mover.home)
      ..setTranslationRaw(
        mover.home.storage[12] + x,
        mover.home.storage[13],
        mover.home.storage[14],
      );
    mover.instance.setWorld(_moverAt);
  }

  /// Whether what is laid is still changing by itself: fading in or out,
  /// with a life that runs out, or pushed out by newer ones.
  bool get changing {
    final decals = _decals;
    if (decals == null || decals.liveDecals == 0) return false;
    final f = _file;
    if (f.lifetime > 0) return true;
    if (decals.liveDecals > _quality.quality.maxDecals) return true;
    for (final d in decals.decals) {
      if (!d.isLaid || d.age < f.fadeIn + 0.05) return true;
    }
    return false;
  }

  /// Fills [scene]'s meshes with the stage and its decals as they are now —
  /// cutting what was laid since the last time.
  void write(Render3DScene scene) {
    scene.instances
      ..clear()
      ..addAll(instances);
    final decals = _decals;
    if (decals == null) {
      scene.decals.clear();
      return;
    }
    final laying = _laying;
    _laying = false;
    if (laying) {
      _watch
        ..reset()
        ..start();
    }
    decals.writeScene(scene, _surfacesIn);
    if (laying) {
      _watch.stop();
      _layMs = _watch.elapsedMicroseconds / 1000;
    }
  }

  void _surfacesIn(
    Aabb3 box,
    void Function(MeshInstance instance, Entity? entity) visit,
  ) {
    for (final s in _surfaces) {
      if (s.instance.bounds.intersects(box)) visit(s.instance, s.entity);
    }
  }

  // ── Numbers ──────────────────────────────────────────────────────────

  /// Decals laid (or waiting to be).
  int get liveDecals => _decals?.liveDecals ?? 0;

  /// Triangles the decals were cut into.
  int get triangles {
    var n = 0;
    for (final d in _decals?.decals ?? const <Decal3D>[]) {
      n += d.triangles;
    }
    return n;
  }

  /// Meshes (draw calls) the decals take.
  int get meshes => _decals?.meshes ?? 0;

  /// Decal meshes built so far.
  int get rebuilds => _decals?.rebuilds ?? 0;

  /// Times every decal was laid again (an edit).
  int get relays => _relays;

  /// Milliseconds the last frame that cut decals spent on them.
  double get layMs => _layMs;

  /// Lets the decals and the stage go.
  void dispose() {
    _decals?.clear();
    _placed.clear();
    _world.dispose();
  }
}
