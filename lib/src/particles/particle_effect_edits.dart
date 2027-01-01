import 'package:just_game_engine/just_game_engine_3d.dart';

/// The particle window's edits of an effect's emitters, each giving the
/// effect it makes: add, remove, duplicate, move, enable and rename — a
/// rename takes every sub-emitter that fired the old name along with it.
abstract final class ParticleEffectEdits {
  /// [wanted], or `wanted 2`, `wanted 3`… — the first no emitter of
  /// [file] is called (but [except], the emitter being renamed).
  static String uniqueName(
    ParticleEffectFile file,
    String wanted, {
    int? except,
  }) {
    final base = wanted.trim().isEmpty ? 'Emitter' : wanted.trim();
    bool taken(String name) {
      for (var i = 0; i < file.emitters.length; i++) {
        if (i != except && file.emitters[i].name == name) return true;
      }
      return false;
    }

    if (!taken(base)) return base;
    // `sparks 2` duplicated is `sparks 3`, not `sparks 2 2`.
    final numbered = RegExp(r'^(.*) (\d+)$').firstMatch(base);
    final stem = numbered?.group(1) ?? base;
    var n = numbered == null ? 2 : int.parse(numbered.group(2)!) + 1;
    while (taken('$stem $n')) {
      n++;
    }
    return '$stem $n';
  }

  /// [emitter] added at [at] (the end by default), its name made one no
  /// other emitter has.
  static ParticleEffectFile add(
    ParticleEffectFile file,
    ParticleEmitterSpec emitter, {
    int? at,
  }) {
    final list = [...file.emitters];
    final named = emitter.copyWith(name: uniqueName(file, emitter.name));
    list.insert((at ?? list.length).clamp(0, list.length), named);
    return file.copyWith(emitters: list);
  }

  /// The emitter at [index] taken away, and what fired it (sub-emitters
  /// naming it) with it.
  static ParticleEffectFile remove(ParticleEffectFile file, int index) {
    if (index < 0 || index >= file.emitters.length) return file;
    final gone = file.emitters[index];
    // Only when it was the one the name found.
    final fired = identical(file.emitterNamed(gone.name), gone);
    final list = [
      for (var i = 0; i < file.emitters.length; i++)
        if (i != index)
          fired
              ? _withoutFiring(file.emitters[i], gone.name)
              : file.emitters[i],
    ];
    return file.copyWith(emitters: list);
  }

  static ParticleEmitterSpec _withoutFiring(
    ParticleEmitterSpec e,
    String name,
  ) {
    if (!e.subEmitters.any((s) => s.emitter == name)) return e;
    return e.copyWith(
      subEmitters: [
        for (final s in e.subEmitters)
          if (s.emitter != name) s,
      ],
    );
  }

  /// A copy of the emitter at [index] put after it, named as one no other
  /// emitter is.
  static ParticleEffectFile duplicate(ParticleEffectFile file, int index) {
    if (index < 0 || index >= file.emitters.length) return file;
    final source = file.emitters[index];
    return add(file, source, at: index + 1);
  }

  /// The emitter at [from] moved to [to] (an index in the list as it is
  /// after taking it out).
  static ParticleEffectFile move(ParticleEffectFile file, int from, int to) {
    final n = file.emitters.length;
    if (from < 0 || from >= n) return file;
    final target = to.clamp(0, n - 1);
    if (target == from) return file;
    final list = [...file.emitters];
    final e = list.removeAt(from);
    list.insert(target, e);
    return file.copyWith(emitters: list);
  }

  /// The emitter at [index] played or not.
  static ParticleEffectFile setEnabled(
    ParticleEffectFile file,
    int index,
    bool enabled,
  ) => replace(file, index, file.emitters[index].copyWith(enabled: enabled));

  /// The emitter at [index] called [name] (made unique), and every
  /// sub-emitter that fired it by its old name firing it by the new one.
  static ParticleEffectFile rename(
    ParticleEffectFile file,
    int index,
    String name,
  ) {
    if (index < 0 || index >= file.emitters.length) return file;
    final old = file.emitters[index];
    final next = uniqueName(file, name, except: index);
    if (next == old.name) return file;
    // Sub-emitters found the first emitter of that name: only when this is
    // it do they follow it.
    final follow = identical(file.emitterNamed(old.name), old);
    final list = <ParticleEmitterSpec>[];
    for (var i = 0; i < file.emitters.length; i++) {
      var e = i == index ? old.copyWith(name: next) : file.emitters[i];
      if (follow && e.subEmitters.any((s) => s.emitter == old.name)) {
        e = e.copyWith(
          subEmitters: [
            for (final s in e.subEmitters)
              s.emitter == old.name ? s.copyWith(emitter: next) : s,
          ],
        );
      }
      list.add(e);
    }
    return file.copyWith(emitters: list);
  }

  /// The emitter at [index] replaced by [emitter].
  static ParticleEffectFile replace(
    ParticleEffectFile file,
    int index,
    ParticleEmitterSpec emitter,
  ) {
    if (index < 0 || index >= file.emitters.length) return file;
    final list = [...file.emitters];
    list[index] = emitter;
    return file.copyWith(emitters: list);
  }

  /// The keys of an emitter each card of the window holds: what its reset
  /// takes back to the defaults.
  static const Map<String, List<String>> cardKeys = {
    'emission': [
      'duration',
      'loop',
      'prewarm',
      'delay',
      'maxParticles',
      'space',
      'rate',
      'rateOverDistance',
      'bursts',
      'triggeredOnly',
    ],
    'shape': ['shape'],
    'start': [
      'lifetime',
      'speed',
      'size',
      'aspect',
      'rotation',
      'spin',
      'color',
      'intensity',
    ],
    'forces': ['gravity', 'drag', 'force', 'inheritVelocity', 'noise'],
    'overLife': ['colorOverLife', 'sizeOverLife', 'speedOverLife'],
    'collision': ['collision'],
    'subEmitters': ['subEmitters'],
    'render': ['render'],
    'trail': ['trail'],
    'quality': ['minQuality'],
  };

  /// Whether [card]'s values of [emitter] differ from the defaults.
  static bool cardChanged(ParticleEmitterSpec emitter, String card) {
    final saved = emitter.toJson();
    return cardKeys[card]!.any(saved.containsKey);
  }

  /// [emitter] with [card]'s values back to the defaults.
  static ParticleEmitterSpec resetCard(
    ParticleEmitterSpec emitter,
    String card,
  ) {
    final keys = cardKeys[card]!;
    return ParticleEmitterSpec.read(
      emitter.toJson()..removeWhere((k, _) => keys.contains(k)),
    );
  }

  /// What the editor sees wrong with [file] besides
  /// [ParticleEffectFile.validate]: emitters that let nothing out, sprites
  /// the engine doesn't make, sheets with fewer frames than they use. By
  /// emitter index; -1 for the effect.
  static List<(int, String)> hints(ParticleEffectFile file) {
    final hints = <(int, String)>[];
    final fired = <String>{
      for (final e in file.emitters)
        for (final s in e.subEmitters) s.emitter,
    };
    for (var i = 0; i < file.emitters.length; i++) {
      final e = file.emitters[i];
      if (!e.enabled) continue;
      final emits =
          e.rate.max > 0 || e.rateOverDistance > 0 || e.bursts.isNotEmpty;
      if (e.triggeredOnly) {
        if (!fired.contains(e.name)) {
          hints.add((
            i,
            '"${e.name}" is triggered only, and no emitter fires it.',
          ));
        }
      } else if (!emits) {
        hints.add((
          i,
          '"${e.name}" lets nothing out: give it a rate or a burst.',
        ));
      }
      if (e.render.texture.isEmpty &&
          !ParticleSprites.byName.containsKey(e.render.sprite)) {
        hints.add((
          i,
          '"${e.name}" is drawn with "${e.render.sprite}", which is not a '
              'built-in sprite: it shows as a soft dot.',
        ));
      }
      final trail = e.trail;
      if (trail != null &&
          trail.texture.isEmpty &&
          !ParticleSprites.byName.containsKey(trail.sprite)) {
        hints.add((
          i,
          '"${e.name}"\'s trail is drawn with "${trail.sprite}", which is not '
              'a built-in sprite: it shows as a soft dot.',
        ));
      }
      final mesh = e.render.mesh;
      if (mesh != null &&
          mesh.isBuiltIn &&
          ParticleMesh.named(mesh.mesh) == null) {
        hints.add((
          i,
          '"${e.name}" is drawn as "${mesh.mesh}", which is not a built-in '
              'mesh: it shows as a chunk.',
        ));
      }
      final sheet = e.render.sheet;
      if (e.render.texture.isNotEmpty &&
          sheet.frames > sheet.columns * sheet.rows) {
        hints.add((
          i,
          '"${e.name}" uses ${sheet.frames} frames of a '
              '${sheet.columns} × ${sheet.rows} sheet.',
        ));
      }
    }
    return hints;
  }
}
