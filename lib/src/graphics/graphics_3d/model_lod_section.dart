import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/material.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show LodLevelSettings, LodTransition, ModelLodBuilder, ModelLodInfo, ModelLodSettings;

/// A model's levels of detail in its workspace: a preset or levels of its
/// own (how much of the model each keeps, how far off its shape it may be,
/// below what size it is drawn), when the model is culled, how it changes
/// level, its small parts dropped; what the last cook made of each level,
/// and a level to preview.
///
/// They are built when the model is cooked (its workspace's Save), by what
/// a kit installed ([ModelLodBuilder.installed]: just_lod_kit's).
@internal
class ModelLodSection extends StatelessWidget {
  /// The section for [settings] (null: none), edited through [onChanged].
  const ModelLodSection({
    super.key,
    required this.settings,
    required this.onChanged,
    this.built,
    this.previewLevel = 0,
    this.onPreviewLevel,
    this.onGenerate,
  });

  /// The levels asked for; null for none.
  final ModelLodSettings? settings;

  /// Told the levels asked for now (null: none).
  final ValueChanged<ModelLodSettings?> onChanged;

  /// What the last cook made of them; null before one.
  final ModelLodInfo? built;

  /// The level the preview shows, and where a new one is told.
  final int previewLevel;
  final ValueChanged<int>? onPreviewLevel;

  /// Saves and cooks: builds the levels. Null when it cannot.
  final VoidCallback? onGenerate;

  static TextStyle get _label => TextStyle(color: EditorTheme.textMuted, fontSize: 11);
  static TextStyle get _small => TextStyle(color: EditorTheme.textSecondary, fontSize: 10.5, height: 1.4);

  Widget _row(String label, Widget field) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    child: Row(
      children: [
        SizedBox(width: 92, child: Text(label, style: _label)),
        Expanded(child: field),
      ],
    ),
  );

  String _preset(ModelLodSettings? s) {
    if (s == null || s.isEmpty) return 'off';
    if (s == ModelLodSettings.character) return 'character';
    if (s == ModelLodSettings.prop) return 'prop';
    return 'custom';
  }

  static String _pc(double v) => (v * 100).toStringAsFixed(v < 0.1 ? 1 : 0);

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final builder = ModelLodBuilder.installed;
    final preset = _preset(s);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EditorSectionHeader('Levels of detail'),
        _row(
          'Levels',
          EditorSegmented<String>(
            value: preset,
            options: const [('off', 'Off'), ('character', 'Character'), ('prop', 'Prop'), ('custom', 'Custom')],
            tooltips: const {
              'character': 'Three levels from a few metres; small parts dropped far off',
              'prop': 'Two levels; culled when it is a dot',
              'custom': 'Levels of your own, below',
            },
            onChanged: (v) => onChanged(switch (v) {
              'off' => null,
              'character' => ModelLodSettings.character,
              'prop' => ModelLodSettings.prop,
              _ => s ?? ModelLodSettings.character.copyWith(),
            }),
          ),
        ),
        if (s != null && !s.isEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
            child: Text('keeps · off at most · drawn below (screen height)', style: _small),
          ),
          for (var i = 0; i < s.levels.length; i++) _level(s, i),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: Row(
              children: [
                EditorIconButton(
                  icon: Icons.add,
                  tooltip: 'Another level, coarser',
                  onTap: s.levels.length >= 6
                      ? null
                      : () {
                          final last = s.levels.last;
                          onChanged(
                            s.copyWith(
                              levels: [
                                ...s.levels,
                                LodLevelSettings(
                                  ratio: last.ratio / 2,
                                  maxError: last.maxError * 2,
                                  screenSize: last.screenSize / 2,
                                ),
                              ],
                            ),
                          );
                        },
                ),
                EditorIconButton(
                  icon: Icons.remove,
                  tooltip: 'Without the coarsest level',
                  onTap: s.levels.length <= 1
                      ? null
                      : () => onChanged(s.copyWith(levels: s.levels.sublist(0, s.levels.length - 1))),
                ),
              ],
            ),
          ),
          _row(
            'Cull below',
            CommitTextField(
              key: ValueKey('cull:${s.cullScreenSize}'),
              value: '${s.cullScreenSize}',
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              accept: (t) => (double.tryParse(t) ?? -1) >= 0,
              onCommit: (t) => onChanged(s.copyWith(cullScreenSize: double.parse(t))),
            ),
          ),
          _row(
            'Drop parts',
            CommitTextField(
              key: ValueKey('parts:${s.partScreenSize}'),
              value: '${s.partScreenSize}',
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              accept: (t) => (double.tryParse(t) ?? -1) >= 0,
              onCommit: (t) => onChanged(s.copyWith(partScreenSize: double.parse(t))),
            ),
          ),
          _row(
            'Transition',
            EditorSegmented<LodTransition>(
              value: s.transition,
              options: const [(LodTransition.crossFade, 'Fade'), (LodTransition.pop, 'Pop')],
              tooltips: const {
                LodTransition.crossFade: 'A short screen-door fade: both levels drawn a moment',
                LodTransition.pop: 'An instant switch: cheapest',
              },
              onChanged: (v) => onChanged(s.copyWith(transition: v)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              children: [
                EditorButton(
                  label: 'Generate LODs',
                  icon: Icons.layers_outlined,
                  kind: EditorButtonKind.primary,
                  onPressed: builder == null ? null : onGenerate,
                ),
              ],
            ),
          ),
          if (builder == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
              child: Text(
                'Nothing to build them with: add just_lod_kit (LodKit.install, its LodModule) to the project.',
                style: _small.copyWith(color: EditorTheme.warning),
              ),
            ),
          if (built != null) ..._built(built!),
        ],
      ],
    );
  }

  Widget _level(ModelLodSettings s, int i) {
    final l = s.levels[i];
    void put(LodLevelSettings next) => onChanged(s.copyWith(levels: [...s.levels]..[i] = next));
    Widget number(String key, double value, String suffix, bool Function(double) ok, LodLevelSettings Function(double) make) =>
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 4),
            child: CommitTextField(
              key: ValueKey('$key$i:$value'),
              value: suffix == '%' ? _pc(value) : '$value',
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              accept: (t) {
                final v = double.tryParse(t);
                return v != null && ok(suffix == '%' ? v / 100 : v);
              },
              onCommit: (t) => put(make(suffix == '%' ? double.parse(t) / 100 : double.parse(t))),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Row(
        children: [
          SizedBox(width: 28, child: Text('L${i + 1}', style: _label)),
          number('ratio', l.ratio, '%', (v) => v > 0 && v <= 1,
              (v) => LodLevelSettings(ratio: v, maxError: l.maxError, screenSize: l.screenSize)),
          number('error', l.maxError, '%', (v) => v > 0 && v <= 1,
              (v) => LodLevelSettings(ratio: l.ratio, maxError: v, screenSize: l.screenSize)),
          number('size', l.screenSize, '', (v) => v > 0 && v <= 4,
              (v) => LodLevelSettings(ratio: l.ratio, maxError: l.maxError, screenSize: v)),
        ],
      ),
    );
  }

  List<Widget> _built(ModelLodInfo info) => [
    Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Text(
        [
          for (var i = 0; i < info.triangles.length; i++)
            'L$i: ${info.triangles[i]} triangles'
                '${i < info.errors.length && i > 0 ? ' · ${_pc(info.errors[i])}% off' : ''}'
                '${i > 0 && i - 1 < info.screenSizes.length ? ' · below ${info.screenSizes[i - 1]}' : ''}',
        ].join('\n'),
        style: _small,
      ),
    ),
    if (onPreviewLevel != null)
      _row(
        'Preview',
        EditorSegmented<int>(
          value: previewLevel.clamp(0, info.levelCount - 1),
          options: [for (var i = 0; i < info.levelCount; i++) (i, 'L$i')],
          onChanged: onPreviewLevel!,
        ),
      ),
  ];
}
