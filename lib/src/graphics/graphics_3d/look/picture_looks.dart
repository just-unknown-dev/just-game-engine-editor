import 'package:flutter/material.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

/// Ready-made looks for a [PostProcessVolumeComponent], as one undo step
/// each. A look sets the colours and the lens; exposure and focus are the
/// place's own, and stay.
abstract final class PictureLooks {
  /// Every look by name.
  static final Map<String, void Function(PostProcessVolumeComponent v)> all = {
    'As it is': (_) {},
    'Warm film': (v) => v
      ..setsColors = true
      ..temperature = 0.22
      ..saturation = 0.94
      ..contrast = 1.08
      ..shadows = const Color(0xFF7A8088)
      ..highlights = const Color(0xFF8C8478)
      ..setsLens = true
      ..vignette = 0.25
      ..grain = 0.03,
    'Cold': (v) => v
      ..setsColors = true
      ..temperature = -0.32
      ..saturation = 0.85
      ..contrast = 1.05
      ..setsLens = true
      ..vignette = 0.15,
    'Vivid': (v) => v
      ..setsColors = true
      ..saturation = 1.3
      ..contrast = 1.1,
    'Bleak': (v) => v
      ..setsColors = true
      ..temperature = -0.08
      ..saturation = 0.5
      ..contrast = 1.18
      ..setsLens = true
      ..vignette = 0.3
      ..grain = 0.05,
    'Noir': (v) => v
      ..setsColors = true
      ..saturation = 0
      ..contrast = 1.35
      ..setsLens = true
      ..vignette = 0.5
      ..grain = 0.09,
    'Old photo': (v) => v
      ..setsColors = true
      ..temperature = 0.45
      ..saturation = 0.45
      ..contrast = 0.92
      ..shadows = const Color(0xFF8A8074)
      ..setsLens = true
      ..vignette = 0.45
      ..grain = 0.07,
    'Dream': (v) => v
      ..setsColors = true
      ..tint = 0.1
      ..temperature = 0.08
      ..contrast = 0.88
      ..setsLens = true
      ..vignette = 0.12
      ..bloom = 1.6,
  };

  /// Gives [volume] the look [name]: its colours and lens as they come,
  /// then the look's.
  static void apply(
    EditorScope scope,
    PostProcessVolumeComponent volume,
    String name,
  ) {
    final look = all[name];
    if (look == null) return;
    final edit = ComponentEdit.begin(scope, volume);
    final plain = PostProcessVolumeComponent();
    volume
      ..setsColors = false
      ..temperature = plain.temperature
      ..tint = plain.tint
      ..saturation = plain.saturation
      ..contrast = plain.contrast
      ..filter = plain.filter
      ..shadows = plain.shadows
      ..midtones = plain.midtones
      ..highlights = plain.highlights
      ..lookup = plain.lookup
      ..setsLens = false
      ..vignette = plain.vignette
      ..vignetteStart = plain.vignetteStart
      ..grain = plain.grain
      ..motionBlur = plain.motionBlur
      ..bloom = plain.bloom;
    look(volume);
    edit.commit('Look: $name');
  }

  /// The looks to press, on a volume's card.
  static Widget section(BuildContext context, Component volume) {
    final scope = EditorScopeProvider.maybeOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Looks: colours and lens, to start from',
          style: TextStyle(color: EditorTheme.textMuted, fontSize: 10),
        ),
        const SizedBox(height: 4),
        Wrap(
          runSpacing: 4,
          children: [
            for (final name in all.keys)
              EditorChip(
                label: name,
                selected: false,
                onTap: () {
                  if (scope == null) return;
                  scope.history.breakMerge();
                  apply(scope, volume as PostProcessVolumeComponent, name);
                },
              ),
          ],
        ),
      ],
    );
  }
}
