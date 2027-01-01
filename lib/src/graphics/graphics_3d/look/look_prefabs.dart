import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

import 'look_fields.dart';

/// What gives a 3-D level its look, in the Add menu: lights and picture
/// volumes, and the world outdoors.
abstract final class LookPrefabs {
  /// The Add menu's groups.
  static const List<PrefabCategory> categories = [
    PrefabCategory(label: 'Lights', order: 21),
    PrefabCategory(label: 'Outdoors', order: 22),
  ];

  static const _light = Color(0xFFFFCA28);
  static const _outdoors = Color(0xFF4FC3F7);

  /// Every one.
  static List<PrefabDefinition> get all => [
    _of(
      'sun',
      'Sun',
      Icons.wb_sunny_outlined,
      'Light on the whole level from far off, with its shadows. A Time of '
          'day brings its own.',
      () => [Light3DComponent(kind: Light3DKind.directional, intensity: 3)],
      lift: 6,
      turn: Vector3(-0.9, 0.6, 0),
    ),
    _of(
      'point',
      'Point light',
      Icons.lightbulb_outline,
      'A bulb: shines every way, as far as its range.',
      () => [
        Light3DComponent(
          color: LightColour.ofKelvin(LightColour.lamps['Light bulb']!),
          range: 8,
        ),
      ],
      lift: 2.5,
    ),
    _of(
      'spot',
      'Spot light',
      Icons.highlight_outlined,
      'A cone of light, straight down to begin with.',
      () => [
        Light3DComponent(
          kind: Light3DKind.spot,
          intensity: 30,
          range: 10,
          innerConeAngle: 0.35,
          outerConeAngle: 0.6,
        ),
      ],
      lift: 5,
      turn: Vector3(-math.pi / 2, 0, 0),
    ),
    _of(
      'volume',
      'Picture volume',
      Icons.camera_outlined,
      'Changes the picture for a camera inside a box, or everywhere: '
          'exposure, colours, focus, lens.',
      () => [
        PostProcessVolumeComponent(everywhere: false, size: Vector3(8, 4, 8)),
      ],
      lift: 2,
    ),
    _of(
      'sky',
      'Sky',
      Icons.wb_twilight_rounded,
      'The sky and the light from all round, with a few clouds.',
      () => [EnvironmentComponent(atmosphere: true, clouds: 0.25, wisps: 0.3)],
      outdoors: true,
    ),
    _of(
      'time',
      'Time of day',
      Icons.schedule,
      'Sun, moon, stars and their light by the hour.',
      () => [TimeOfDayComponent()],
      outdoors: true,
    ),
    _of(
      'weather',
      'Weather',
      Icons.thunderstorm_outlined,
      'Clouds, wind, rain, snow, fog and storms.',
      () => [WeatherComponent(kind: WeatherKind.cloudy)],
      outdoors: true,
    ),
    _of(
      'sea',
      'Sea',
      Icons.waves,
      'Water to the horizon, at the height it is placed.',
      () => [Water3DComponent()],
      outdoors: true,
    ),
    _of(
      'lake',
      'Lake',
      Icons.water,
      'A sheet of water: drag its sides.',
      () => [Water3DComponent(width: 20, depth: 20, waves: 0.08, clarity: 3)],
      outdoors: true,
    ),
    _of(
      'grass',
      'Grass',
      Icons.grass,
      'Grass over a rectangle of level ground: drag its sides.',
      () => [Grass3DComponent(width: 20, depth: 20)],
      outdoors: true,
    ),
  ];

  static PrefabDefinition _of(
    String id,
    String name,
    IconData icon,
    String description,
    List<Component> Function() make, {
    bool outdoors = false,
    double lift = 0,
    Vector3? turn,
  }) {
    List<Component> at(Vector3 position) => [
      TransformComponent(position: position, euler: turn),
      ...make(),
    ];
    return PrefabDefinition(
      id: 'look.$id',
      name: name,
      category: categories[outdoors ? 1 : 0].label,
      icon: icon,
      color: outdoors ? _outdoors : _light,
      description: description,
      namePrefix: name,
      placement: PrefabPlacement.point,
      dimensions: Dimensions.threeD,
      build: (position, size) => at(Vector3(position.dx, position.dy, 0)),
      // Up is -Y; a lamp hangs over what was clicked.
      buildAt: (surface) => at(
        Vector3(
          surface.position.x,
          surface.position.y - lift,
          surface.position.z,
        ),
      ),
    );
  }
}
