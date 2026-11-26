import 'package:just_game_engine/just_game_engine_3d.dart';

import 'particle_preview.dart';

/// An effect to start from: the particle window's presets, and what a new
/// effect file is made of.
///
/// Distances are metres and times seconds, in the engine's axes: +Y is
/// down, so gravity above 0 pulls down and below 0 lifts (smoke, flames);
/// +Z is the effect's forward, the way a cone points.
final class ParticlePreset {
  /// A preset called [label].
  const ParticlePreset(
    this.id,
    this.label,
    this.detail,
    this.file, {
    this.aim = ParticleAim.forward,
  });

  /// Its id: what the window's menu gives back.
  final String id;

  /// Its name in the editor.
  final String label;

  /// A line on what it is.
  final String detail;

  /// The effect.
  final ParticleEffectFile file;

  /// Which way the preview points it best.
  final ParticleAim aim;

  /// Every preset, as the menus list them.
  static const List<ParticlePreset> all = [
    muzzleFlash,
    tracer,
    sparks,
    debris,
    smoke,
    fire,
    explosion,
    dust,
  ];

  /// The preset with [id], or null.
  static ParticlePreset? byId(String? id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// What a new effect file holds: one emitter letting soft dots out in a
  /// cone, looping, to change into anything.
  static const ParticleEffectFile starter = ParticleEffectFile(
    emitters: [
      ParticleEmitterSpec(
        name: 'particles',
        duration: 2,
        loop: true,
        rate: ParticleRange(20),
        shape: ParticleShapeSpec(
          kind: ParticleShapeKind.cone,
          radius: 0.05,
          angle: 20,
        ),
        lifetime: ParticleRange(1, 1.5),
        speed: ParticleRange(1, 2),
        size: ParticleRange(0.08, 0.12),
        intensity: ParticleRange(1.5),
        color: ParticleGradient([(0, 0xFFFFD9A0), (1, 0xFFFFA860)]),
        colorOverLife: ParticleGradient([(0, 0xFFFFFFFF), (1, 0x00FFFFFF)]),
        gravity: ParticleRange(0.2),
      ),
    ],
  );

  /// A gun's flash: a star and flame out of the barrel (moving with it), a
  /// few fast sparks and a wisp of smoke, and a short light.
  static const ParticlePreset muzzleFlash = ParticlePreset(
    'muzzleFlash',
    'Muzzle flash',
    "A gun's flash: a star and a flame along the barrel, sparks, a wisp of "
        'smoke and a light.',
    ParticleEffectFile(
      cullDistance: 60,
      light: ParticleLightSpec(
        color: 0xFFFFC27A,
        intensity: 8,
        range: 3,
        duration: 0.06,
      ),
      emitters: [
        ParticleEmitterSpec(
          name: 'flame',
          duration: 0.05,
          maxParticles: 8,
          space: ParticleSpace.local,
          bursts: [ParticleBurst(count: ParticleRange(2, 3))],
          shape: ParticleShapeSpec(
            kind: ParticleShapeKind.cone,
            radius: 0,
            angle: 6,
            offset: (0, 0, 0.09),
          ),
          lifetime: ParticleRange(0.035, 0.05),
          speed: ParticleRange(0.6, 1.4),
          size: ParticleRange(0.05, 0.065),
          rotation: ParticleRange(0, 360),
          intensity: ParticleRange(4, 6),
          color: ParticleGradient([(0, 0xFFFFD48A), (1, 0xFFFF9A3C)]),
          colorOverLife: ParticleGradient([
            (0, 0xFFFFFFFF),
            (0.6, 0xFFFFD080),
            (1, 0x00FF8030),
          ]),
          sizeOverLife: ParticleCurve([(0, 0.7), (0.4, 1.1), (1, 1.25)]),
          render: ParticleRenderSpec(
            sprite: 'flame',
            facing: ParticleFacing.stretched,
            speedScale: 0,
            lengthScale: 3.6,
          ),
        ),
        ParticleEmitterSpec(
          name: 'star',
          duration: 0.05,
          maxParticles: 4,
          space: ParticleSpace.local,
          bursts: [ParticleBurst(count: ParticleRange(1))],
          shape: ParticleShapeSpec(offset: (0, 0, 0.03)),
          lifetime: ParticleRange(0.03, 0.045),
          speed: ParticleRange(0),
          size: ParticleRange(0.17, 0.25),
          rotation: ParticleRange(0, 360),
          intensity: ParticleRange(3.5, 5),
          color: ParticleGradient([(0, 0xFFFFC870)]),
          colorOverLife: ParticleGradient([(0, 0xFFFFFFFF), (1, 0x00FFB060)]),
          sizeOverLife: ParticleCurve([(0, 0.8), (1, 1.2)]),
          render: ParticleRenderSpec(sprite: 'star'),
        ),
        ParticleEmitterSpec(
          name: 'sparks',
          duration: 0.05,
          maxParticles: 24,
          bursts: [ParticleBurst(count: ParticleRange(4, 7))],
          shape: ParticleShapeSpec(
            kind: ParticleShapeKind.cone,
            radius: 0,
            angle: 14,
            offset: (0, 0, 0.03),
          ),
          lifetime: ParticleRange(0.05, 0.12),
          speed: ParticleRange(10, 18),
          size: ParticleRange(0.006, 0.01),
          intensity: ParticleRange(6, 10),
          color: ParticleGradient([(0, 0xFFFFD08A)]),
          colorOverLife: ParticleGradient([(0, 0xFFFFFFFF), (1, 0x00FF7A30)]),
          gravity: ParticleRange(0.3),
          drag: 1,
          render: ParticleRenderSpec(
            sprite: 'spark',
            facing: ParticleFacing.stretched,
            speedScale: 0.012,
            lengthScale: 3,
          ),
          minQuality: ParticleQualityLevel.medium,
        ),
        ParticleEmitterSpec(
          name: 'smoke',
          duration: 0.05,
          delay: ParticleRange(0.015),
          maxParticles: 40,
          bursts: [ParticleBurst(count: ParticleRange(2, 3))],
          shape: ParticleShapeSpec(
            kind: ParticleShapeKind.cone,
            radius: 0.005,
            angle: 20,
            offset: (0, 0, 0.04),
          ),
          lifetime: ParticleRange(0.6, 1),
          speed: ParticleRange(0.4, 1),
          size: ParticleRange(0.05, 0.08),
          rotation: ParticleRange(0, 360),
          spin: ParticleRange(-40, 40),
          color: ParticleGradient([(0, 0xFFB4B4B4)]),
          colorOverLife: ParticleGradient([
            (0, 0x00FFFFFF),
            (0.1, 0x59FFFFFF),
            (1, 0x00FFFFFF),
          ]),
          sizeOverLife: ParticleCurve([(0, 0.8), (1, 3.2)]),
          gravity: ParticleRange(-0.06),
          drag: 2.2,
          noise: ParticleNoiseSpec(strength: 0.35, frequency: 2, scroll: 1),
          render: ParticleRenderSpec(
            sprite: 'smoke',
            blend: ParticleBlend.alpha,
          ),
          minQuality: ParticleQualityLevel.medium,
        ),
      ],
    ),
  );

  /// A shower of sparks — a grinder, a cut cable — that bounce on the
  /// ground and leave flecks where they land.
  static const ParticlePreset sparks = ParticlePreset(
    'sparks',
    'Sparks',
    'A shower of sparks that bounce on the ground, leaving flecks where '
        'they land.',
    ParticleEffectFile(
      emitters: [
        ParticleEmitterSpec(
          name: 'sparks',
          duration: 1,
          loop: true,
          maxParticles: 160,
          rate: ParticleRange(60),
          bursts: [ParticleBurst(count: ParticleRange(6, 10))],
          shape: ParticleShapeSpec(
            kind: ParticleShapeKind.cone,
            radius: 0.02,
            angle: 25,
          ),
          lifetime: ParticleRange(0.5, 1.1),
          speed: ParticleRange(3, 6),
          size: ParticleRange(0.012, 0.02),
          intensity: ParticleRange(4, 7),
          color: ParticleGradient([(0, 0xFFFFF0C0), (1, 0xFFFFA040)]),
          colorOverLife: ParticleGradient([
            (0, 0xFFFFFFFF),
            (0.7, 0xFFFFB070),
            (1, 0x00FF5020),
          ]),
          gravity: ParticleRange(0.9, 1.1),
          drag: 0.4,
          collision: ParticleCollisionSpec(
            mode: ParticleCollisionMode.ground,
            bounce: 0.35,
            friction: 0.25,
          ),
          subEmitters: [
            ParticleSubEmitterSpec(
              emitter: 'flecks',
              trigger: ParticleSubEmitterTrigger.collision,
              probability: 0.4,
              inheritColor: true,
            ),
          ],
          render: ParticleRenderSpec(
            sprite: 'spark',
            facing: ParticleFacing.stretched,
            speedScale: 0.018,
            lengthScale: 2.5,
          ),
        ),
        ParticleEmitterSpec(
          name: 'flecks',
          triggeredOnly: true,
          maxParticles: 60,
          lifetime: ParticleRange(0.08, 0.16),
          speed: ParticleRange(0),
          size: ParticleRange(0.02, 0.03),
          intensity: ParticleRange(2),
          colorOverLife: ParticleGradient([(0, 0xFFFFFFFF), (1, 0x00FFFFFF)]),
          minQuality: ParticleQualityLevel.medium,
        ),
      ],
    ),
  );

  /// Smoke rising and spreading: a chimney, a smouldering wreck.
  static const ParticlePreset smoke = ParticlePreset(
    'smoke',
    'Smoke',
    'Smoke rising, turning and spreading as it thins: a chimney, a wreck.',
    ParticleEffectFile(
      emitters: [
        ParticleEmitterSpec(
          name: 'smoke',
          duration: 2,
          loop: true,
          prewarm: true,
          maxParticles: 60,
          rate: ParticleRange(8, 10),
          shape: ParticleShapeSpec(
            kind: ParticleShapeKind.sphere,
            radius: 0.15,
            randomDirection: 0.3,
          ),
          lifetime: ParticleRange(3, 4.5),
          speed: ParticleRange(0.1, 0.3),
          size: ParticleRange(0.35, 0.55),
          rotation: ParticleRange(0, 360),
          spin: ParticleRange(-25, 25),
          color: ParticleGradient([(0, 0xFF8A8580), (1, 0xFF5E5A57)]),
          colorOverLife: ParticleGradient([
            (0, 0x00FFFFFF),
            (0.12, 0x8CFFFFFF),
            (0.6, 0x59FFFFFF),
            (1, 0x00FFFFFF),
          ]),
          sizeOverLife: ParticleCurve([(0, 0.6), (1, 2.6)]),
          gravity: ParticleRange(-0.05, -0.08),
          drag: 0.6,
          force: (0.25, 0, 0),
          noise: ParticleNoiseSpec(strength: 0.4, frequency: 0.8, scroll: 0.5),
          render: ParticleRenderSpec(
            sprite: 'smoke',
            blend: ParticleBlend.alpha,
            softness: 0.4,
          ),
        ),
      ],
    ),
    aim: ParticleAim.up,
  );

  /// A bullet's tracer: one bright streak flying fast, its trail fading
  /// behind it, ending where it meets the world.
  static const ParticlePreset tracer = ParticlePreset(
    'tracer',
    'Tracer',
    "A bullet's streak: a fast spark with a fading trail, ending where it "
        'hits the world.',
    ParticleEffectFile(
      emitters: [
        ParticleEmitterSpec(
          name: 'tracer',
          duration: 0.01,
          maxParticles: 2,
          bursts: [ParticleBurst(count: ParticleRange(1))],
          shape: ParticleShapeSpec(offset: (0, 0, 0.25)),
          lifetime: ParticleRange(0.08),
          speed: ParticleRange(120),
          size: ParticleRange(0.025),
          intensity: ParticleRange(6),
          color: ParticleGradient([(0, 0xFFFFD890)]),
          collision: ParticleCollisionSpec(
            mode: ParticleCollisionMode.world,
            bounce: 0,
            friction: 0,
            lifeLoss: 1,
          ),
          render: ParticleRenderSpec(
            sprite: 'spark',
            facing: ParticleFacing.stretched,
            speedScale: 0.004,
            lengthScale: 3,
          ),
          trail: ParticleTrailSpec(
            lifetime: 0.06,
            minDistance: 0.4,
            maxPoints: 24,
            width: ParticleCurve([(0, 1), (1, 0.3)]),
            color: ParticleGradient([(0, 0xB3FFFFFF), (1, 0x00FF9A40)]),
            sprite: 'spark',
          ),
        ),
      ],
    ),
  );

  /// Chunks of something broken, flung out tumbling and bouncing: small
  /// lit meshes.
  static const ParticlePreset debris = ParticlePreset(
    'debris',
    'Debris',
    'Chunks of rubble flung out, tumbling and bouncing off the world: lit '
        'meshes.',
    ParticleEffectFile(
      emitters: [
        ParticleEmitterSpec(
          name: 'chunks',
          duration: 0.05,
          maxParticles: 24,
          bursts: [ParticleBurst(count: ParticleRange(8, 12))],
          shape: ParticleShapeSpec(
            kind: ParticleShapeKind.cone,
            radius: 0.05,
            angle: 50,
          ),
          lifetime: ParticleRange(1.2, 2),
          speed: ParticleRange(2.5, 5),
          size: ParticleRange(0.05, 0.12),
          aspect: ParticleRange(0.7, 1.2),
          rotation: ParticleRange(0, 360),
          spin: ParticleRange(-540, 540),
          sizeOverLife: ParticleCurve([(0, 1), (0.85, 1), (1, 0)]),
          gravity: ParticleRange(1),
          drag: 0.2,
          collision: ParticleCollisionSpec(
            mode: ParticleCollisionMode.world,
            bounce: 0.35,
            friction: 0.4,
          ),
          render: ParticleRenderSpec(mesh: ParticleMeshSpec()),
        ),
        ParticleEmitterSpec(
          name: 'dust',
          duration: 0.05,
          maxParticles: 12,
          bursts: [ParticleBurst(count: ParticleRange(6, 8))],
          shape: ParticleShapeSpec(
            kind: ParticleShapeKind.hemisphere,
            radius: 0.1,
          ),
          lifetime: ParticleRange(0.8, 1.4),
          speed: ParticleRange(0.4, 1),
          size: ParticleRange(0.25, 0.4),
          rotation: ParticleRange(0, 360),
          color: ParticleGradient([(0, 0xFF8C8278)]),
          colorOverLife: ParticleGradient([(0, 0x99FFFFFF), (1, 0x00FFFFFF)]),
          sizeOverLife: ParticleCurve([(0, 0.6), (1, 1.8)]),
          drag: 2,
          render: ParticleRenderSpec(
            sprite: 'smoke',
            blend: ParticleBlend.alpha,
            softness: 0.3,
          ),
          minQuality: ParticleQualityLevel.medium,
        ),
      ],
    ),
    aim: ParticleAim.up,
  );

  /// A campfire's flames, glow and embers.
  static const ParticlePreset fire = ParticlePreset(
    'fire',
    'Fire',
    "A campfire: flames licking up, a glow at its foot and embers drifting "
        'off.',
    ParticleEffectFile(
      emitters: [
        ParticleEmitterSpec(
          name: 'flames',
          duration: 1,
          loop: true,
          prewarm: true,
          maxParticles: 80,
          rate: ParticleRange(40),
          shape: ParticleShapeSpec(
            kind: ParticleShapeKind.circle,
            radius: 0.18,
            thickness: 1,
          ),
          lifetime: ParticleRange(0.5, 0.9),
          speed: ParticleRange(0.05, 0.15),
          size: ParticleRange(0.22, 0.32),
          rotation: ParticleRange(0, 360),
          spin: ParticleRange(-60, 60),
          intensity: ParticleRange(2, 3),
          color: ParticleGradient([(0, 0xFFFFC060), (1, 0xFFFF8030)]),
          colorOverLife: ParticleGradient([
            (0, 0x00FFFFFF),
            (0.15, 0xFFFFE0A0),
            (0.6, 0xFFFF7A2A),
            (1, 0x00B03010),
          ]),
          sizeOverLife: ParticleCurve([(0, 0.7), (0.3, 1), (1, 0.3)]),
          gravity: ParticleRange(-0.25, -0.35),
          drag: 1.5,
          noise: ParticleNoiseSpec(strength: 0.8, frequency: 2.5, scroll: 2),
          render: ParticleRenderSpec(sprite: 'smoke'),
        ),
        ParticleEmitterSpec(
          name: 'glow',
          duration: 1,
          loop: true,
          prewarm: true,
          maxParticles: 6,
          rate: ParticleRange(4),
          shape: ParticleShapeSpec(offset: (0, 0, 0.1)),
          lifetime: ParticleRange(0.8, 1.2),
          speed: ParticleRange(0),
          size: ParticleRange(0.8, 1),
          intensity: ParticleRange(1.2),
          color: ParticleGradient([(0, 0xFFFF9040)]),
          colorOverLife: ParticleGradient([
            (0, 0x00FFFFFF),
            (0.4, 0x80FFFFFF),
            (1, 0x00FFFFFF),
          ]),
          render: ParticleRenderSpec(sprite: 'softDot'),
        ),
        ParticleEmitterSpec(
          name: 'embers',
          duration: 1,
          loop: true,
          maxParticles: 40,
          rate: ParticleRange(10),
          shape: ParticleShapeSpec(
            kind: ParticleShapeKind.circle,
            radius: 0.15,
            randomDirection: 0.5,
          ),
          lifetime: ParticleRange(1.2, 2.2),
          speed: ParticleRange(0.2, 0.5),
          size: ParticleRange(0.012, 0.022),
          intensity: ParticleRange(4, 6),
          color: ParticleGradient([(0, 0xFFFFD080), (1, 0xFFFF7030)]),
          colorOverLife: ParticleGradient([
            (0, 0xFFFFFFFF),
            (0.8, 0xFFFFA060),
            (1, 0x00FF4010),
          ]),
          gravity: ParticleRange(-0.12, -0.2),
          drag: 0.5,
          noise: ParticleNoiseSpec(strength: 1.5, frequency: 1.5, scroll: 1),
          render: ParticleRenderSpec(sprite: 'softDot'),
          minQuality: ParticleQualityLevel.medium,
        ),
      ],
    ),
    aim: ParticleAim.up,
  );

  /// An explosion: a flash, a fireball, a shockwave on the ground, debris
  /// and smoke, and a bright light.
  static const ParticlePreset explosion = ParticlePreset(
    'explosion',
    'Explosion',
    'A flash and a fireball, a ring along the ground, sparks and debris, '
        'then smoke; a bright light.',
    ParticleEffectFile(
      cullDistance: 150,
      light: ParticleLightSpec(
        color: 0xFFFFB060,
        intensity: 40,
        range: 12,
        duration: 0.45,
        curve: ParticleCurve([(0, 1), (0.2, 0.6), (1, 0)]),
        offset: (0, 0, 0.5),
      ),
      emitters: [
        ParticleEmitterSpec(
          name: 'flash',
          duration: 0.05,
          maxParticles: 2,
          bursts: [ParticleBurst(count: ParticleRange(1))],
          shape: ParticleShapeSpec(offset: (0, 0, 0.4)),
          lifetime: ParticleRange(0.12),
          speed: ParticleRange(0),
          size: ParticleRange(3),
          intensity: ParticleRange(6),
          color: ParticleGradient([(0, 0xFFFFE6B0)]),
          colorOverLife: ParticleGradient([(0, 0xFFFFFFFF), (1, 0x00FFA040)]),
          sizeOverLife: ParticleCurve([(0, 0.5), (1, 1.2)]),
          render: ParticleRenderSpec(sprite: 'softDot'),
        ),
        ParticleEmitterSpec(
          name: 'fireball',
          duration: 0.05,
          maxParticles: 24,
          bursts: [ParticleBurst(count: ParticleRange(14, 18))],
          shape: ParticleShapeSpec(
            kind: ParticleShapeKind.hemisphere,
            radius: 0.4,
          ),
          lifetime: ParticleRange(0.5, 0.8),
          speed: ParticleRange(2, 4),
          size: ParticleRange(0.9, 1.3),
          rotation: ParticleRange(0, 360),
          spin: ParticleRange(-90, 90),
          intensity: ParticleRange(3, 4),
          color: ParticleGradient([(0, 0xFFFFD27A), (1, 0xFFFF8A3A)]),
          colorOverLife: ParticleGradient([
            (0, 0xFFFFFFFF),
            (0.35, 0xFFFF7A30),
            (1, 0x00401808),
          ]),
          sizeOverLife: ParticleCurve([(0, 0.5), (0.3, 1.1), (1, 1.5)]),
          speedOverLife: ParticleCurve([(0, 1), (0.4, 0.15), (1, 0)]),
          gravity: ParticleRange(-0.2),
          render: ParticleRenderSpec(sprite: 'smoke'),
        ),
        ParticleEmitterSpec(
          name: 'shockwave',
          duration: 0.05,
          maxParticles: 2,
          bursts: [ParticleBurst(count: ParticleRange(1))],
          shape: ParticleShapeSpec(),
          lifetime: ParticleRange(0.35),
          speed: ParticleRange(0),
          size: ParticleRange(1),
          intensity: ParticleRange(2),
          color: ParticleGradient([(0, 0xFFFFD6A0)]),
          colorOverLife: ParticleGradient([(0, 0xB3FFFFFF), (1, 0x00FFFFFF)]),
          sizeOverLife: ParticleCurve([(0, 0.5), (1, 7)]),
          render: ParticleRenderSpec(
            sprite: 'shockwave',
            facing: ParticleFacing.flat,
          ),
          minQuality: ParticleQualityLevel.medium,
        ),
        ParticleEmitterSpec(
          name: 'debris',
          duration: 0.05,
          maxParticles: 40,
          bursts: [ParticleBurst(count: ParticleRange(20, 30))],
          shape: ParticleShapeSpec(
            kind: ParticleShapeKind.hemisphere,
            radius: 0.3,
          ),
          lifetime: ParticleRange(1, 1.8),
          speed: ParticleRange(4, 9),
          size: ParticleRange(0.04, 0.09),
          rotation: ParticleRange(0, 360),
          spin: ParticleRange(-720, 720),
          color: ParticleGradient([(0, 0xFF4A4038), (1, 0xFF6E6052)]),
          gravity: ParticleRange(1.2),
          drag: 0.3,
          collision: ParticleCollisionSpec(
            mode: ParticleCollisionMode.ground,
            bounce: 0.3,
            friction: 0.5,
          ),
          render: ParticleRenderSpec(
            sprite: 'debris',
            blend: ParticleBlend.alpha,
          ),
        ),
        ParticleEmitterSpec(
          name: 'sparks',
          duration: 0.05,
          maxParticles: 60,
          bursts: [ParticleBurst(count: ParticleRange(30, 45))],
          shape: ParticleShapeSpec(
            kind: ParticleShapeKind.hemisphere,
            radius: 0.3,
          ),
          lifetime: ParticleRange(0.4, 0.9),
          speed: ParticleRange(8, 16),
          size: ParticleRange(0.02, 0.035),
          intensity: ParticleRange(5, 8),
          color: ParticleGradient([(0, 0xFFFFE0A0), (1, 0xFFFF9040)]),
          colorOverLife: ParticleGradient([(0, 0xFFFFFFFF), (1, 0x00FF5020)]),
          gravity: ParticleRange(1),
          drag: 1.2,
          render: ParticleRenderSpec(
            sprite: 'spark',
            facing: ParticleFacing.stretched,
            speedScale: 0.02,
            lengthScale: 2,
          ),
          minQuality: ParticleQualityLevel.medium,
        ),
        ParticleEmitterSpec(
          name: 'smoke',
          duration: 0.05,
          delay: ParticleRange(0.1),
          maxParticles: 30,
          bursts: [ParticleBurst(count: ParticleRange(12, 16))],
          shape: ParticleShapeSpec(
            kind: ParticleShapeKind.hemisphere,
            radius: 0.8,
          ),
          lifetime: ParticleRange(2.5, 4),
          speed: ParticleRange(0.8, 2),
          size: ParticleRange(1.2, 1.8),
          rotation: ParticleRange(0, 360),
          spin: ParticleRange(-20, 20),
          color: ParticleGradient([(0, 0xFF3A3532), (1, 0xFF5A5450)]),
          colorOverLife: ParticleGradient([
            (0, 0x00FFFFFF),
            (0.1, 0xD9FFFFFF),
            (1, 0x00FFFFFF),
          ]),
          sizeOverLife: ParticleCurve([(0, 0.7), (1, 2.2)]),
          gravity: ParticleRange(-0.05),
          drag: 1.4,
          noise: ParticleNoiseSpec(strength: 0.5, frequency: 0.5, scroll: 0.4),
          render: ParticleRenderSpec(
            sprite: 'smoke',
            blend: ParticleBlend.alpha,
          ),
        ),
      ],
    ),
    aim: ParticleAim.up,
  );

  /// A puff of dust off the ground — a landing, a footstep, a hit on dirt.
  static const ParticlePreset dust = ParticlePreset(
    'dust',
    'Dust',
    'A puff of dust rolling out along the ground, with a few grains: a '
        'landing, a footstep, a hit on dirt.',
    ParticleEffectFile(
      cullDistance: 50,
      emitters: [
        ParticleEmitterSpec(
          name: 'puff',
          duration: 0.05,
          maxParticles: 24,
          bursts: [ParticleBurst(count: ParticleRange(10, 14))],
          shape: ParticleShapeSpec(
            kind: ParticleShapeKind.circle,
            radius: 0.08,
          ),
          lifetime: ParticleRange(0.8, 1.4),
          speed: ParticleRange(0.8, 1.6),
          size: ParticleRange(0.18, 0.28),
          rotation: ParticleRange(0, 360),
          spin: ParticleRange(-30, 30),
          color: ParticleGradient([(0, 0xFFB09C84), (1, 0xFF8E8072)]),
          colorOverLife: ParticleGradient([
            (0, 0x00FFFFFF),
            (0.1, 0xA6FFFFFF),
            (1, 0x00FFFFFF),
          ]),
          sizeOverLife: ParticleCurve([(0, 0.6), (1, 2.4)]),
          gravity: ParticleRange(-0.03),
          drag: 3,
          noise: ParticleNoiseSpec(strength: 0.3, frequency: 2, scroll: 1),
          render: ParticleRenderSpec(
            sprite: 'dust',
            blend: ParticleBlend.alpha,
          ),
        ),
        ParticleEmitterSpec(
          name: 'grains',
          duration: 0.05,
          maxParticles: 16,
          bursts: [ParticleBurst(count: ParticleRange(6, 10))],
          shape: ParticleShapeSpec(
            kind: ParticleShapeKind.cone,
            radius: 0.05,
            angle: 45,
          ),
          lifetime: ParticleRange(0.6, 1),
          speed: ParticleRange(1.5, 3),
          size: ParticleRange(0.015, 0.03),
          rotation: ParticleRange(0, 360),
          spin: ParticleRange(-720, 720),
          color: ParticleGradient([(0, 0xFF5E544A), (1, 0xFF8A7B6A)]),
          colorOverLife: ParticleGradient([
            (0, 0xFFFFFFFF),
            (0.8, 0xFFFFFFFF),
            (1, 0x00FFFFFF),
          ]),
          gravity: ParticleRange(1.2),
          drag: 0.3,
          collision: ParticleCollisionSpec(
            mode: ParticleCollisionMode.ground,
            bounce: 0.25,
            friction: 0.4,
          ),
          render: ParticleRenderSpec(
            sprite: 'debris',
            blend: ParticleBlend.alpha,
          ),
        ),
      ],
    ),
    aim: ParticleAim.up,
  );

  /// Emitters to add to an effect: a plain one, then each preset's own.
  static List<(String, ParticleEmitterSpec)> get emitterTemplates => [
    for (final p in all)
      for (final e in p.file.emitters) (p.label, e),
  ];
}
