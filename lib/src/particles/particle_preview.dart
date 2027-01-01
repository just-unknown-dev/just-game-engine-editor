import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_game_engine/just_game_engine_3d.dart';

/// Which way the preview points an effect.
enum ParticleAim {
  /// Its forward (+Z, the way a cone points) across the view: a muzzle's
  /// flash, a spray.
  forward('Forward'),

  /// Its forward straight up, standing on the ground: a fire, a fountain,
  /// sparks off a floor.
  up('Up');

  const ParticleAim(this.label);

  /// Its name in the editor.
  final String label;
}

/// Plays one particle effect for the particle window's preview: a real
/// [Particles3D] running the file being edited (through
/// [ParticleEffects3D.preview]), at the engine's fixed step, with play,
/// pause, scrub, speed, loop and a quality.
///
/// Nothing is allocated as it plays: [advance] steps the same simulation
/// and [write] fills the scene's draws and lights in place. A new file, a
/// seek or a quality starts the simulation again from the beginning and
/// runs it to where the preview was, so what a time shows is always the
/// same (one seed).
final class ParticlePreview {
  /// The preview of the effect at [path] (its key in [effects]).
  ParticlePreview({
    required this.path,
    Future<Uint8List> Function(String path)? read,
  }) : effects = ParticleEffects3D(read ?? _unread);

  static Future<Uint8List> _unread(String path) =>
      Future.error(StateError('The preview reads no files: $path'));

  /// The effect's path: what it is known by in [effects].
  final String path;

  /// Where the effect is read from: always the edited file
  /// ([ParticleEffects3D.preview]).
  final ParticleEffects3D effects;

  /// The step the simulation runs at, seconds: the engine's fixed step.
  static const double step = 1 / 60;

  /// The most steps one [advance] runs: a long frame plays slower rather
  /// than all at once.
  static const int maxStepsPerAdvance = 6;

  /// How long a preview of an effect that never ends runs before it loops,
  /// at the most and the least, seconds.
  static const double longest = 8, shortest = 1;

  Particles3D? _particles;
  ParticleEffectInstance3D? _instance;
  ParticleEffectFile _file = const ParticleEffectFile();
  bool _shown = false;

  /// What makes a project image a texture, once there is a GPU.
  GpuTexture? Function(String path)? textureOf;

  /// What makes a mesh particle's mesh, once there is a GPU.
  List<ParticleMeshPart3D>? Function(ParticleMeshSpec mesh)? meshOf;

  /// The file it plays.
  ParticleEffectFile get file => _file;

  /// Seconds the effect has played.
  double get time => _time;
  double _time = 0;

  // Effect seconds not yet stepped, and how far into the next step the
  // last frame drew.
  double _carry = 0;

  // Seconds waited after a one-shot effect played out, before it loops.
  double _rested = 0;

  /// How fast it plays: 1 as made.
  double speed = 1;

  /// Whether it starts again when it ends.
  bool loop = true;

  /// Whether it is playing (not paused).
  bool get playing => _playing;
  bool _playing = true;

  /// What is shown ([ParticleQuality3D.of]).
  ParticleQualityLevel get quality => _quality;
  ParticleQualityLevel _quality = ParticleQualityLevel.high;

  /// Which way the effect points.
  ParticleAim get aim => _aim;
  ParticleAim _aim = ParticleAim.forward;

  /// Where the ground is (engine +Y is down: below the effect is +Y):
  /// what [ParticleCollisionMode.ground] bounces on.
  double get groundY => _groundY;
  double _groundY = 0.5;

  final Quaternion _turn = Quaternion.identity();
  final Vector3 _origin = Vector3.zero();

  /// The seconds of the effect the scrub bar spans: how long it plays, or
  /// — for an effect that never ends — long enough to see it settle.
  double get length => lengthOf(_file);

  /// [length] for [file].
  static double lengthOf(ParticleEffectFile file) {
    final l = file.length;
    if (l.isFinite) return math.max(l, step);
    var settle = 0.0;
    for (final e in file.emitters) {
      if (!e.enabled || e.triggeredOnly) continue;
      final cycle = e.loop ? math.max(e.duration, e.lifetime.max) : e.duration;
      settle = math.max(settle, e.delay.max + cycle + e.lifetime.max);
    }
    return settle.clamp(shortest, longest).toDouble();
  }

  /// Whether the effect never ends by itself (an emitter loops).
  bool get endless => !_file.length.isFinite;

  /// How long a one-shot effect rests between plays when looping: long
  /// enough to see it is over, short enough to watch it again and again.
  double get rest => (length * 0.4).clamp(0.15, 0.6).toDouble();

  /// Particles alive now.
  int get liveParticles => _particles?.liveParticles ?? 0;

  /// Effects the preview runs: 1, or 0 before a file.
  int get liveEffects => _particles?.liveEffects ?? 0;

  /// Microseconds the last [advance] spent simulating.
  int get stepMicros => _stepMicros;
  int _stepMicros = 0;

  /// Milliseconds a frame's simulation takes, smoothed.
  double get simulationMs => _simMs;
  double _simMs = 0;

  final Stopwatch _watch = Stopwatch();

  /// The ground the effect stands on or flies over, for
  /// [ParticleCollisionMode.ground]: the grid's plane.
  ({Vector3 point, Vector3 normal})? _ground(Vector3 from, double distance) =>
      (point: Vector3(from.x, _groundY, from.z), normal: Vector3(0, -1, 0));

  /// The world particles collide with ([ParticleCollisionMode.world]): the
  /// grid's plane, met by a ray heading down onto it.
  ({Vector3 point, Vector3 normal})? _ray(
    Vector3 from,
    Vector3 direction,
    double distance,
    int layers,
  ) {
    if (direction.y <= 1e-9 || from.y > _groundY) return null;
    final t = (_groundY - from.y) / direction.y;
    if (t > distance) return null;
    return (
      point: Vector3(
        from.x + direction.x * t,
        _groundY,
        from.z + direction.z * t,
      ),
      normal: Vector3(0, -1, 0),
    );
  }

  /// Plays [file] from where the preview is: a value changed shows at
  /// once, at the same time into the effect.
  void show(ParticleEffectFile file) {
    _file = file;
    _shown = true;
    effects.preview(path, file);
    _rebuild(math.min(_time, length));
  }

  /// Plays from the beginning.
  void restart() {
    _rested = 0;
    _rebuild(0);
  }

  /// Shows the effect [seconds] in (within [length]); paused stays paused.
  void seek(double seconds) {
    _rested = 0;
    _rebuild(seconds.clamp(0, length).toDouble());
  }

  /// Plays, or starts again from the beginning when it has ended.
  void play() {
    if (_playing) return;
    _playing = true;
    if (ended) restart();
  }

  /// Pauses where it is.
  void pause() => _playing = false;

  /// Shows what [level] shows.
  void setQuality(ParticleQualityLevel level) {
    if (level == _quality) return;
    _quality = level;
    _rebuild(_time);
  }

  /// Points the effect as [aim] says, over the ground [groundY] below.
  void setAim(ParticleAim aim, {double? groundY}) {
    if (aim == _aim && (groundY == null || groundY == _groundY)) return;
    _aim = aim;
    if (groundY != null) _groundY = groundY;
    _rebuild(_time);
  }

  /// Whether a one-shot effect has played out (an endless one has when it
  /// reached [length]).
  bool get ended {
    final i = _instance;
    if (i == null) return true;
    if (endless) return _time >= length - 1e-9;
    return i.isFinished;
  }

  // A new simulation of the file, run to [to] seconds in: a new one each
  // time, so its random numbers are the same each time. None before a
  // file is shown: it would go looking for one.
  void _rebuild(double to) {
    if (!_shown) return;
    final particles = _particles =
        Particles3D(effects: effects, quality: ParticleQuality3D.of(_quality))
          ..textureOf = textureOf
          ..meshOf = meshOf
          ..groundProbe = _ground
          ..raycast = _ray;
    _turn.setFrom(
      _aim == ParticleAim.up
          ? Particles3D.turnTowards(Vector3(0, -1, 0))
          : Quaternion.identity(),
    );
    _instance = particles.add(path, at: _origin, rotation: _turn);
    _time = 0;
    _carry = 0;
    // Endless effects run to their window; one-shots as far as asked.
    final steps = (to / step).round();
    _watch
      ..reset()
      ..start();
    for (var s = 0; s < steps; s++) {
      particles.step(step);
    }
    _watch.stop();
    _time = steps * step;
  }

  /// One step on, playing or not: to look at a fast effect frame by frame.
  void stepOnce() {
    final particles = _particles;
    if (particles == null) return;
    if (ended) {
      restart();
      return;
    }
    particles.step(step);
    _time += step;
    _carry = 0;
  }

  /// Plays [seconds] of wall time on, at [speed]: as many fixed steps as
  /// that makes (at most [maxStepsPerAdvance]), looping or stopping at the
  /// end. Whether anything changed (something to draw).
  bool advance(double seconds) {
    final particles = _particles;
    if (particles == null || !_playing || seconds <= 0) return false;
    if (ended) {
      if (!loop) {
        _playing = false;
        return false;
      }
      // A one-shot rests a moment before it plays again; an endless one
      // starts over at once.
      _rested += seconds;
      if (!endless && _rested < rest) return false;
      restart();
      return true;
    }
    _carry += seconds * speed;
    var steps = 0;
    _watch
      ..reset()
      ..start();
    while (_carry >= step && steps < maxStepsPerAdvance) {
      particles.step(step);
      _carry -= step;
      _time += step;
      steps++;
    }
    _watch.stop();
    // Behind by more than the steps allowed: let it go, don't catch up.
    if (_carry > step) _carry = step * 0.999;
    _stepMicros = _watch.elapsedMicroseconds;
    _simMs = _simMs * 0.85 + _stepMicros / 1000 * 0.15;
    if (endless && _time >= length && !loop) _playing = false;
    return steps > 0;
  }

  /// Fills [scene]'s particles, trails and mesh particles (and adds its
  /// lights) as [view]'s camera sees them, between the last step and the
  /// next. The draws are the preview's own, reused frame to frame.
  void write(Render3DScene scene, Render3DView view) {
    final particles = _particles;
    if (particles == null) {
      scene.particles.clear();
      scene.ribbons.clear();
      scene.particleMeshes.clear();
      return;
    }
    final alpha = (_carry / step).clamp(0.0, 1.0);
    particles
      ..writeScene(scene, view, alpha)
      ..writeLights(scene.lights, alpha);
  }

  /// Draws the last [write] filled — particles, trails and mesh
  /// particles: the draw calls they take.
  static int drawsIn(Render3DScene scene) {
    var n = 0;
    for (final d in scene.particles) {
      if (d.count > 0) n++;
    }
    for (final d in scene.ribbons) {
      if (d.vertexCount >= 3) n++;
    }
    for (final b in scene.particleMeshes) {
      if (b.count > 0) n++;
    }
    return n;
  }

  /// Lets the simulation go.
  void dispose() {
    _particles?.clear();
    _particles = null;
    _instance = null;
    effects.clear();
  }
}
