import 'package:just_game_engine/just_game_engine_3d.dart' show DecalFile;

/// A decal to start from: what New decal and the window's Start from…
/// offer — a bullet's hole, a scorch, a crack, a road's markings.
///
/// Each is made of the engine's built-in decals, so it needs no image.
final class DecalPreset {
  const DecalPreset._(this.id, this.label, this.detail, this.file);

  /// What it is known by.
  final String id;

  /// Its name in the editor.
  final String label;

  /// A line on what it is for.
  final String detail;

  /// The decal.
  final DecalFile file;

  /// A bullet's hole in stone or plaster, one of two chipped ways: the
  /// shooter's sample.
  static const DecalPreset bulletHole = DecalPreset._(
    'bulletHole',
    'Bullet hole',
    'A hole a shot leaves in stone or plaster',
    DecalFile(size: (0.07, 0.1), depth: 0.08),
  );

  /// A hole punched in metal: a bright raised rim.
  static const DecalPreset metalHole = DecalPreset._(
    'metalHole',
    'Metal hole',
    'A hole punched in metal, its rim bright',
    DecalFile(sprite: 'bulletHoleMetal', size: (0.05, 0.065), depth: 0.06),
  );

  /// A burn's soft black, big enough for an explosion.
  static const DecalPreset scorch = DecalPreset._(
    'scorch',
    'Scorch',
    'The black an explosion or a fire leaves',
    DecalFile(
      sprite: 'scorch',
      size: (0.9, 1.3),
      depth: 0.5,
      opacity: 0.9,
      angleFade: (70, 88),
    ),
  );

  /// Cracks running out from a point.
  static const DecalPreset crack = DecalPreset._(
    'crack',
    'Crack',
    'Cracks run out from a hit in a wall or a floor',
    DecalFile(
      sprite: 'crack',
      size: (0.35, 0.6),
      depth: 0.12,
      normalStrength: 1.3,
    ),
  );

  /// A splash of red paint, glossy.
  static const DecalPreset splat = DecalPreset._(
    'splat',
    'Paint splat',
    'A splash of paint, tinted and glossy',
    DecalFile(
      sprite: 'splat',
      size: (0.45, 0.75),
      depth: 0.25,
      color: 0xFFD8342C,
      roughness: 0.3,
      metallic: 0,
      angleFade: (70, 88),
    ),
  );

  /// Dirt laid along walls and floors, wrapping round corners.
  static const DecalPreset grime = DecalPreset._(
    'grime',
    'Grime',
    'Dirt on a wall or a floor, round its corners',
    DecalFile(
      sprite: 'grime',
      size: (0.8, 1.4),
      depth: 0.6,
      opacity: 0.85,
      angleFade: (75, 89),
      onMoving: false,
    ),
  );

  /// A dark glossy puddle, only on what is level.
  static const DecalPreset puddle = DecalPreset._(
    'puddle',
    'Puddle',
    'Water on the ground: dark and glossy, never up a wall',
    DecalFile(
      sprite: 'puddle',
      size: (0.9, 1.6),
      aspect: 0.7,
      depth: 0.2,
      angleFade: (15, 30),
      onMoving: false,
    ),
  );

  /// A boot's print that stays a while.
  static const DecalPreset footprint = DecalPreset._(
    'footprint',
    'Footprint',
    'A boot\'s print, pointing up the decal; gone after a while',
    DecalFile(
      sprite: 'footprint',
      size: (0.36, 0.38),
      depth: 0.12,
      rotation: (0, 0),
      opacity: 0.8,
      lifetime: 20,
      fadeOut: 3,
      angleFade: (35, 55),
    ),
  );

  /// A road's arrow, pointing up the decal.
  static const DecalPreset arrow = DecalPreset._(
    'arrow',
    'Road arrow',
    'A worn arrow painted on a road, pointing up the decal',
    DecalFile(
      sprite: 'arrow',
      size: (1.2, 1.2),
      aspect: 2.5,
      depth: 0.3,
      rotation: (0, 0),
      color: 0xFFF2F2EE,
      angleFade: (40, 60),
      onMoving: false,
    ),
  );

  /// A road's stripe, three metres along the decal.
  static const DecalPreset stripe = DecalPreset._(
    'stripe',
    'Road stripe',
    'A painted line three metres long, yellow',
    DecalFile(
      sprite: 'stripe',
      size: (0.19, 0.19),
      aspect: 15.8,
      depth: 0.3,
      rotation: (0, 0),
      color: 0xFFF5C542,
      angleFade: (40, 60),
      onMoving: false,
    ),
  );

  /// What a new decal file holds: a bullet's hole.
  static DecalFile get starter => bulletHole.file;

  /// Every preset, in the order offered.
  static const List<DecalPreset> all = [
    bulletHole,
    metalHole,
    scorch,
    crack,
    splat,
    grime,
    puddle,
    footprint,
    arrow,
    stripe,
  ];

  /// The preset known by [id], or null.
  static DecalPreset? byId(String? id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }
}
