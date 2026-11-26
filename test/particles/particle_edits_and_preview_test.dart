// The particle window's edits of an effect's emitters (names kept unique,
// a rename taking what fires the emitter along, a removal taking it away),
// its card resets and hints, its presets, and the preview's simulation:
// the same picture at the same time, looping, quality, a new file shown at
// the same time into it.
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine_editor/src/particles/particles.dart';

void main() {
  const sparks = ParticleEmitterSpec(
    name: 'sparks',
    bursts: [ParticleBurst(count: ParticleRange(10))],
    subEmitters: [ParticleSubEmitterSpec(emitter: 'flecks')],
  );
  const flecks = ParticleEmitterSpec(name: 'flecks', triggeredOnly: true);
  const effect = ParticleEffectFile(emitters: [sparks, flecks]);

  group('edits', () {
    test('names are kept unique', () {
      expect(ParticleEffectEdits.uniqueName(effect, 'smoke'), 'smoke');
      expect(ParticleEffectEdits.uniqueName(effect, 'sparks'), 'sparks 2');
      final two = ParticleEffectEdits.add(effect, sparks);
      expect(two.emitters.last.name, 'sparks 2');
      final three = ParticleEffectEdits.duplicate(two, 2);
      expect(three.emitters.map((e) => e.name), [
        'sparks',
        'flecks',
        'sparks 2',
        'sparks 3',
      ]);
      expect(three.validate(), isEmpty);
    });

    test('a rename takes what fires the emitter along', () {
      final renamed = ParticleEffectEdits.rename(effect, 1, 'embers');
      expect(renamed.emitters[1].name, 'embers');
      expect(renamed.emitters[0].subEmitters.single.emitter, 'embers');
      expect(renamed.validate(), isEmpty);
      // To a name taken: made unique, still followed.
      final taken = ParticleEffectEdits.rename(effect, 1, 'sparks');
      expect(taken.emitters[1].name, 'sparks 2');
      expect(taken.emitters[0].subEmitters.single.emitter, 'sparks 2');
      // Its own name again: nothing changes.
      expect(
        identical(ParticleEffectEdits.rename(effect, 0, 'sparks'), effect),
        isTrue,
      );
    });

    test('a removed emitter takes what fired it with it', () {
      final removed = ParticleEffectEdits.remove(effect, 1);
      expect(removed.emitters.single.name, 'sparks');
      expect(removed.emitters.single.subEmitters, isEmpty);
      expect(removed.validate(), isEmpty);
    });

    test('move, enable and replace', () {
      final moved = ParticleEffectEdits.move(effect, 0, 1);
      expect(moved.emitters.map((e) => e.name), ['flecks', 'sparks']);
      expect(
        ParticleEffectEdits.move(effect, 1, 9).emitters.last.name,
        'flecks',
      );
      final off = ParticleEffectEdits.setEnabled(effect, 0, false);
      expect(off.emitters[0].enabled, isFalse);
      expect(off.emitters[0].bursts, sparks.bursts);
    });

    test('a card back to its defaults', () {
      final e = sparks.copyWith(
        lifetime: const ParticleRange(2, 3),
        speed: const ParticleRange(5),
        drag: 2,
      );
      expect(ParticleEffectEdits.cardChanged(e, 'start'), isTrue);
      expect(ParticleEffectEdits.cardChanged(e, 'render'), isFalse);
      final reset = ParticleEffectEdits.resetCard(e, 'start');
      expect(reset.lifetime, const ParticleRange(1));
      expect(reset.speed, const ParticleRange(1));
      expect(reset.drag, 2, reason: 'another card');
      expect(
        reset.bursts.single.toJson(),
        sparks.bursts.single.toJson(),
        reason: 'another card',
      );
    });

    test('hints: nothing let out, fired by none, a sprite not made', () {
      const file = ParticleEffectFile(
        emitters: [
          ParticleEmitterSpec(name: 'idle'),
          ParticleEmitterSpec(name: 'orphan', triggeredOnly: true),
          ParticleEmitterSpec(
            name: 'odd',
            rate: ParticleRange(5),
            render: ParticleRenderSpec(sprite: 'nope'),
          ),
        ],
      );
      final hints = ParticleEffectEdits.hints(file);
      expect(hints.map((h) => h.$1), [0, 1, 2]);
      expect(hints[0].$2, contains('lets nothing out'));
      expect(hints[1].$2, contains('no emitter fires it'));
      expect(hints[2].$2, contains('not a built-in sprite'));
      expect(ParticleEffectEdits.hints(effect), isEmpty);
    });
  });

  test('every preset reads back as written, and has nothing wrong', () {
    for (final p in ParticlePreset.all) {
      expect(
        ParticleEffectFile.parse(p.file.encode()),
        p.file,
        reason: p.label,
      );
      expect(p.file.validate(), isEmpty, reason: p.label);
      expect(ParticleEffectEdits.hints(p.file), isEmpty, reason: p.label);
    }
    expect(ParticlePreset.starter.validate(), isEmpty);
    expect(ParticlePreset.all.map((p) => p.label), [
      'Muzzle flash',
      'Tracer',
      'Sparks',
      'Debris',
      'Smoke',
      'Fire',
      'Explosion',
      'Dust',
    ]);
  });

  group('preview', () {
    test('the same time shows the same particles', () {
      final sim = ParticlePreview(path: 'a.particles.json')
        ..show(ParticlePreset.fire.file);
      addTearDown(sim.dispose);
      sim.seek(1);
      final at1 = sim.liveParticles;
      expect(at1, greaterThan(0));
      sim.seek(0.4);
      expect(sim.liveParticles, isNot(at1));
      sim.seek(1);
      expect(sim.liveParticles, at1);
      expect(sim.time, closeTo(1, ParticlePreview.step));
    });

    test('plays on at fixed steps, and loops a one-shot after a rest', () {
      final sim = ParticlePreview(path: 'a.particles.json')
        ..show(ParticlePreset.muzzleFlash.file);
      addTearDown(sim.dispose);
      expect(sim.endless, isFalse);
      expect(sim.advance(1 / 60), isTrue);
      expect(sim.liveParticles, greaterThan(0));
      // Played out.
      for (var i = 0; i < 120; i++) {
        sim.advance(1 / 60);
      }
      expect(sim.playing, isTrue, reason: 'it loops');
      // Without the loop it stops at the end.
      sim
        ..loop = false
        ..restart();
      for (var i = 0; i < 200; i++) {
        sim.advance(1 / 60);
      }
      expect(sim.playing, isFalse);
      expect(sim.ended, isTrue);
      sim.play();
      expect(sim.playing, isTrue);
      expect(sim.time, 0, reason: 'played again from the beginning');
    });

    test('an endless effect runs to its window', () {
      final sim = ParticlePreview(path: 'a.particles.json')
        ..show(ParticlePreset.smoke.file);
      addTearDown(sim.dispose);
      expect(sim.endless, isTrue);
      expect(sim.length, inInclusiveRange(1, ParticlePreview.longest));
      sim.seek(100);
      expect(sim.time, closeTo(sim.length, ParticlePreview.step));
    });

    test('a new file shows at the same time into it', () {
      final sim = ParticlePreview(path: 'a.particles.json')
        ..show(ParticlePreset.starter);
      addTearDown(sim.dispose);
      sim.seek(1);
      final before = sim.liveParticles;
      final busier = ParticlePreset.starter.copyWith(
        emitters: [
          ParticlePreset.starter.emitters.single.copyWith(
            rate: const ParticleRange(200),
            maxParticles: 1000,
          ),
        ],
      );
      sim.show(busier);
      expect(sim.time, closeTo(1, ParticlePreview.step));
      expect(sim.liveParticles, greaterThan(before * 5));
      expect(sim.file, busier);
      expect(sim.effects.fileOf('a.particles.json'), busier);
    });

    test('a lower quality shows fewer, and leaves the extras out', () {
      final sim = ParticlePreview(path: 'a.particles.json')
        ..show(ParticlePreset.sparks.file);
      addTearDown(sim.dispose);
      sim.seek(1);
      final high = sim.liveParticles;
      sim.setQuality(ParticleQualityLevel.low);
      expect(sim.liveParticles, lessThan(high));
      expect(sim.time, closeTo(1, ParticlePreview.step));
    });

    test('draws into a scene, its lights too', () {
      final sim = ParticlePreview(path: 'a.particles.json')
        ..show(ParticlePreset.explosion.file);
      addTearDown(sim.dispose);
      sim.advance(1 / 60);
      sim.advance(1 / 60);
      final scene = Render3DScene();
      final view = Render3DView()
        ..width = 64
        ..height = 64
        ..lookAt(Vector3(0, -1, -6), Vector3.zero());
      view.projection.setPerspectiveYDown(1, 1, 0.05, 200);
      sim.write(scene, view);
      expect(ParticlePreview.drawsIn(scene), 1);
      expect(scene.particles.first.count, greaterThan(0));
      expect(scene.lights, hasLength(1), reason: "the explosion's light");
    });
  });

  test('shape lines: each kind, turned with the effect', () {
    for (final kind in ParticleShapeKind.values) {
      final lines = ParticleShapeLines.of(
        ParticleShapeSpec(kind: kind, radius: 0.5),
      );
      expect(lines.length % 6, 0, reason: kind.name);
      expect(lines, isNotEmpty, reason: kind.name);
    }
    // A circle across forward, the effect turned to point up: it lies flat
    // (every point at y = 0).
    final up = Particles3D.turnTowards(Vector3(0, -1, 0));
    final ring = ParticleShapeLines.of(
      const ParticleShapeSpec(kind: ParticleShapeKind.circle),
      turn: up,
    );
    for (var i = 1; i < ring.length; i += 3) {
      expect(ring[i], closeTo(0, 1e-9));
    }
    final forward = ParticleShapeLines.forward(turn: up, reach: 2);
    expect(forward[4], closeTo(-2, 1e-9), reason: 'the arrow points up');
  });
}
