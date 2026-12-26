import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

/// The weather, chosen by its picture: a [WeatherComponent]'s kind.
class WeatherChoice extends StatelessWidget {
  const WeatherChoice({super.key, required this.field});

  /// The kind, and how it is written.
  final FieldEditorContext field;

  static IconData iconOf(WeatherKind kind) => switch (kind) {
    WeatherKind.clear => Icons.wb_sunny_outlined,
    WeatherKind.cloudy => Icons.wb_cloudy_outlined,
    WeatherKind.overcast => Icons.cloud,
    WeatherKind.fog => Icons.foggy,
    WeatherKind.rain => Icons.water_drop_outlined,
    WeatherKind.storm => Icons.thunderstorm_outlined,
    WeatherKind.snow => Icons.ac_unit,
  };

  static String nameOf(WeatherKind kind) =>
      kind.name[0].toUpperCase() + kind.name.substring(1);

  @override
  Widget build(BuildContext context) => Wrap(
    runSpacing: 4,
    children: [
      for (final kind in WeatherKind.values)
        EditorChip(
          label: nameOf(kind),
          icon: iconOf(kind),
          selected: field.value == kind,
          onTap: () => field.onChanged(kind),
        ),
    ],
  );
}

/// A light's colour, with the colours lamps and the sky really have to
/// press: a [Light3DComponent]'s.
class LightColour extends StatelessWidget {
  const LightColour({super.key, required this.field});

  /// The colour, and how it is written.
  final FieldEditorContext field;

  /// Lamps and skies by how warm their light is, in kelvin.
  static const Map<String, double> lamps = {
    'Candle': 1900,
    'Light bulb': 2700,
    'Halogen': 3200,
    'Office light': 4000,
    'Noon sun': 5500,
    'Overcast sky': 6800,
    'Blue sky': 10000,
  };

  /// The colour of something glowing at [kelvin] degrees, 1000..40000, its
  /// strongest part full (Tanner Helland's fit of the black body).
  static Color ofKelvin(double kelvin) {
    final t = kelvin.clamp(1000, 40000) / 100;
    int byte(double v) => v.clamp(0, 255).round();
    final r = t <= 66 ? 255.0 : 329.698727446 * math.pow(t - 60, -0.1332047592);
    final g = t <= 66
        ? 99.4708025861 * math.log(t) - 161.1195681661
        : 288.1221695283 * math.pow(t - 60, -0.0755148492);
    final b = t >= 66
        ? 255.0
        : t <= 19
        ? 0.0
        : 138.5177312231 * math.log(t - 10) - 305.0447927307;
    return Color.fromARGB(255, byte(r), byte(g), byte(b));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      field.editors.forField(field.field)?.call(field) ??
          const SizedBox.shrink(),
      const SizedBox(height: 4),
      Padding(
        padding: const EdgeInsets.only(left: InspectorField.labelWidth),
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final MapEntry(key: name, value: kelvin) in lamps.entries)
              Tooltip(
                message: '$name, ${kelvin.round()} K',
                child: Semantics(
                  button: true,
                  label: name,
                  child: InkResponse(
                    radius: 14,
                    onTap: field.readOnly
                        ? null
                        : () => field.onChanged(ofKelvin(kelvin)),
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: ofKelvin(kelvin),
                        border: Border.all(
                          color: field.value == ofKelvin(kelvin)
                              ? EditorTheme.primaryBright
                              : EditorTheme.borderStrong,
                          width: field.value == ofKelvin(kelvin) ? 2 : 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );
}
