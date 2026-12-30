import 'package:flutter/material.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

import 'day_strip.dart';
import 'look_fields.dart';
import 'picture_looks.dart';

/// What the cards of the components that make a level's look have beyond
/// their fields.
abstract final class LookContributions {
  /// The cards' own controls, and what a folded card says.
  static List<ComponentEditorExtras> get extras => [
    ComponentEditorExtras(
      type: 'TimeOfDayComponent',
      summary: (c) => DayStrip.clock((c as TimeOfDayComponent).hour),
      fieldEditors: {'hour': (c) => DayStrip(field: c)},
    ),
    ComponentEditorExtras(
      type: 'WeatherComponent',
      summary: (c) => WeatherChoice.nameOf((c as WeatherComponent).kind),
      fieldEditors: {'kind': (c) => WeatherChoice(field: c)},
    ),
    ComponentEditorExtras(
      type: 'Light3DComponent',
      summary: (c) => (c as Light3DComponent).kind.name,
      fieldEditors: {'color': (c) => LightColour(field: c)},
    ),
    ComponentEditorExtras(
      type: 'PostProcessVolumeComponent',
      summary: (c) {
        final v = c as PostProcessVolumeComponent;
        return [
          v.everywhere ? 'everywhere' : 'in its box',
          if (v.setsExposure) 'exposure',
          if (v.setsColors) 'colours',
          if (v.setsFocus) 'focus',
          if (v.setsLens) 'lens',
        ].join(', ');
      },
      section: PictureLooks.section,
    ),
  ];

  /// Notes under the cards: what in this level has the say.
  static List<InspectorSection> get sections => [
    InspectorSection(
      id: 'graphics.look',
      order: 63,
      appliesTo: (e) => e.components.any(
        (c) =>
            c is TimeOfDayComponent ||
            c is WeatherComponent ||
            c is EnvironmentComponent ||
            c is Light3DComponent && c.kind == Light3DKind.directional,
      ),
      build: (context, entity, scope) {
        final said = notesOn(entity, scope.world);
        if (said.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
          child: Text(
            said.join('\n'),
            style: TextStyle(
              color: EditorTheme.textMuted,
              fontSize: 11,
              height: 1.35,
            ),
          ),
        );
      },
    ),
  ];

  /// What the author of [entity]'s look should know of the rest of [world]:
  /// which of two is used, and what another thing takes over.
  static List<String> notesOn(Entity entity, World world) {
    ({Entity entity, T component})? used<T extends Component>() {
      final first = Outdoors3D.firstOf<T>(world);
      if (first == null) return null;
      for (final other in world.query([T])) {
        if (identical(other.getComponentByType(first.componentType), first)) {
          return (entity: other, component: first);
        }
      }
      return null;
    }

    String name(Entity e) => e.name ?? 'another entity';
    final time = used<TimeOfDayComponent>();
    final weather = used<WeatherComponent>();
    final sky = used<EnvironmentComponent>();
    final out = <String>[];
    void second<T extends Component>(
      ({Entity entity, T component})? first,
      String what,
    ) {
      if (!entity.hasComponent<T>() || first == null) return;
      if (identical(first.entity, entity)) return;
      out.add('Not used: ${name(first.entity)} has the level\'s $what.');
    }

    second<TimeOfDayComponent>(time, 'time of day');
    second<WeatherComponent>(weather, 'weather');
    second<EnvironmentComponent>(sky, 'environment');
    if (time != null) {
      if (entity.getComponent<Light3DComponent>()?.kind ==
          Light3DKind.directional) {
        out.add('Waits: the sun is that of ${name(time.entity)}, by its hour.');
      }
      if (entity.getComponent<EnvironmentComponent>() case final environment?
          when environment.skybox.isEmpty) {
        out.add(
          'The time of day (${name(time.entity)}) makes the sky and its '
          'light; the colours above wait.',
        );
      }
      if (entity.hasComponent<TimeOfDayComponent>() &&
          (sky?.component.skybox.isNotEmpty ?? false)) {
        out.add(
          '${name(sky!.entity)} has a skybox: it stays the same at any hour.',
        );
      }
    }
    return out;
  }

  /// Picture volumes with a box, marked where they are.
  static final EditorMarker volumes = EditorMarker(
    id: 'pictureVolume',
    name: 'Picture volumes',
    components: const [PostProcessVolumeComponent],
    icon: Icons.camera_outlined,
    color: const Color(0xFFCE93D8),
    where: (e) => !e.getComponent<PostProcessVolumeComponent>()!.everywhere,
  );
}
