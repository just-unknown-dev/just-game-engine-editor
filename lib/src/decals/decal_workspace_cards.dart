part of 'decal_workspace.dart';

/// The decal window's cards: every value of the decal — its look, its
/// shape, its life, the surfaces it takes — and what is wrong with it.
extension DecalWorkspaceCards on DecalWorkspaceState {
  // Each card's name, a line on what it holds, and the values it holds (for
  // its reset).
  static const Map<String, (String, String)> _cardText = {
    'look': (
      'Look',
      'A built-in decal or an image of your own; its tint, how much shows, '
          'and how it takes the light.',
    ),
    'shape': (
      'Shape',
      'How big it is on the surface, its turn, and how far it reaches into '
          'what it lands on.',
    ),
    'life': ('Life', 'How long it stays, and how it comes and goes.'),
    'surfaces': (
      'Surfaces',
      'Which surfaces it lies on: none it meets side on, and things that '
          'move only if it may.',
    ),
  };

  static const DecalFile _defaults = DecalFile();

  /// [f] with [card]'s values back to their defaults.
  static DecalFile resetCard(DecalFile f, String card) => switch (card) {
    'look' => f.copyWith(
      sprite: _defaults.sprite,
      texture: '',
      normalTexture: '',
      color: _defaults.color,
      opacity: _defaults.opacity,
      roughness: _defaults.roughness,
      metallic: _defaults.metallic,
      normalStrength: _defaults.normalStrength,
    ),
    'shape' => f.copyWith(
      size: _defaults.size,
      aspect: _defaults.aspect,
      depth: _defaults.depth,
      rotation: _defaults.rotation,
    ),
    'life' => f.copyWith(
      lifetime: _defaults.lifetime,
      fadeIn: _defaults.fadeIn,
      fadeOut: _defaults.fadeOut,
    ),
    'surfaces' => f.copyWith(
      angleFade: _defaults.angleFade,
      onMoving: _defaults.onMoving,
      projected: _defaults.projected,
    ),
    _ => f,
  };

  Widget _card(String card, List<Widget> rows) {
    final (title, description) = _cardText[card]!;
    final fold = 'decals.$card';
    final changed = resetCard(decal, card) != decal;
    return MaterialCard(
      key: ValueKey('card:$card'),
      title: title,
      description: description,
      folded: _folds.isFolded(fold),
      onFold: (folded) => _update(() => _folds.set(fold, folded)),
      actions: [
        EditorIconButton(
          icon: Icons.restart_alt,
          tooltip: 'Back to its defaults',
          iconSize: 14,
          size: 22,
          onTap: changed
              ? () => change((f) => resetCard(f, card), label: 'Reset $title')
              : null,
        ),
      ],
      children: rows,
    );
  }

  // ── Rows ──────────────────────────────────────────────────────────────

  Widget _row(String label, Widget field, {String? tooltip}) {
    final name = Text(label, style: InspectorField.labelStyle);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: InspectorField.labelWidth,
            child: tooltip == null
                ? name
                : Tooltip(message: tooltip, child: name),
          ),
          Expanded(child: field),
        ],
      ),
    );
  }

  Widget _pair(
    String label,
    (double, double) value,
    DecalFile Function(DecalFile f, (double, double) v) set, {
    String unit = '',
    double? min,
    double? max,
    int decimals = 2,
    bool span = false,
    String? tooltip,
  }) => _row(
    label,
    tooltip: tooltip,
    DecalPairField(
      key: ValueKey('pair:$label'),
      value: value,
      unit: unit,
      min: min,
      max: max,
      decimals: decimals,
      span: span,
      onChanged: (v) => change((f) => set(f, v), label: label),
    ),
  );

  Widget _number(
    String label,
    double value,
    DecalFile Function(DecalFile f, double v) set, {
    double? min,
    int decimals = 2,
    String unit = '',
    String? tooltip,
  }) => _row(
    label,
    tooltip: tooltip,
    Row(
      children: [
        Expanded(
          child: MiniNumberField(
            key: ValueKey('number:$label:$value'),
            value: value,
            fractionDigits: decimals,
            onSubmitted: (v) {
              if (!v.isFinite) return;
              change(
                (f) => set(f, min == null ? v : math.max(min, v)),
                label: label,
              );
            },
          ),
        ),
        if (unit.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(unit, style: _label),
          ),
      ],
    ),
  );

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    DecalFile Function(DecalFile f, double v) set, {
    int decimals = 2,
    String unit = '',
    String? tooltip,
  }) => _row(
    label,
    tooltip: tooltip,
    EditorSlider(
      key: ValueKey('slider:$label'),
      value: value.clamp(min, max).toDouble(),
      min: min,
      max: max,
      step: (max - min) / 100,
      decimals: decimals,
      unit: unit,
      onChanged: (v) => preview((f) => set(f, v), rebuild: false),
      onChangeEnd: (v) => change((f) => set(f, v), label: label),
    ),
  );

  // A value that is the sprite's own below 0, or one of its own: a choice,
  // then a slider under it when it has one.
  Widget _ownOrSet(
    String label,
    double value,
    DecalFile Function(DecalFile f, double v) set, {
    required String own,
    required double start,
    String? tooltip,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      _row(
        label,
        tooltip: tooltip,
        Align(
          alignment: Alignment.centerLeft,
          child: EditorSegmented<bool>(
            key: ValueKey('own:$label'),
            value: value >= 0,
            options: [(false, own), (true, 'Set')],
            onChanged: (v) =>
                change((f) => set(f, v ? start : -1), label: label),
          ),
        ),
      ),
      if (value >= 0)
        _row(
          '',
          EditorSlider(
            key: ValueKey('slider:$label'),
            value: value.clamp(0, 1).toDouble(),
            min: 0,
            max: 1,
            step: 0.01,
            decimals: 2,
            onChanged: (v) => preview((f) => set(f, v), rebuild: false),
            onChangeEnd: (v) => change((f) => set(f, v), label: label),
          ),
        ),
    ],
  );

  Widget _hint(String text, {bool warn = false}) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
    child: Text(
      text,
      style: TextStyle(
        color: warn ? EditorTheme.warning : EditorTheme.textMuted,
        fontSize: 10.5,
      ),
    ),
  );

  // ── The panel ─────────────────────────────────────────────────────────

  Widget _side() {
    final wrong = problems();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            key: const ValueKey('cards'),
            children: [
              if (offersPresets) _presetStrip(),
              const SizedBox(height: 4),
              _lookCard(drawn),
              _shapeCard(drawn),
              _lifeCard(drawn),
              _surfacesCard(drawn),
              const SizedBox(height: 16),
            ],
          ),
        ),
        if (_error case final error?)
          _note('$error', color: EditorTheme.warning),
        if (wrong.isNotEmpty) _problems(wrong),
      ],
    );
  }

  Widget _presetStrip() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Start from a preset', style: InspectorField.labelStyle),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final p in DecalPreset.all)
              EditorChip(
                key: ValueKey('preset:${p.id}'),
                label: p.label,
                tooltip: p.detail,
                selected: false,
                onTap: () => applyPreset(p),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _lookCard(DecalFile f) {
    final image = f.texture.isNotEmpty;
    final custom = image || _imagePicked;
    return _card('look', [
      _row(
        'Drawn with',
        Align(
          alignment: Alignment.centerLeft,
          child: EditorSegmented<bool>(
            key: const ValueKey('look:source'),
            value: custom,
            options: const [(false, 'Built-in decal'), (true, 'Image')],
            tooltips: const {
              false:
                  'One the engine makes, with its own relief: no file '
                  'to ship',
              true:
                  'A project image: colour, its shape in alpha; and a '
                  'normal map',
            },
            onChanged: (v) {
              if (!v) {
                _update(() => _imagePicked = false);
                if (image) {
                  change(
                    (x) => x.copyWith(texture: '', normalTexture: ''),
                    label: 'Built-in decal',
                  );
                }
              } else {
                _update(() => _imagePicked = true);
              }
            },
          ),
        ),
      ),
      if (!custom)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
          child: DecalSpriteGrid(
            sprite: f.sprite,
            onChanged: (name) =>
                change((x) => x.copyWith(sprite: name), label: 'Decal'),
          ),
        )
      else ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: AssetRefFieldRow(
            label: 'Image',
            value: f.texture,
            extensions: const ['png', 'jpg', 'jpeg', 'webp'],
            onChanged: (p) =>
                change((x) => x.copyWith(texture: p), label: 'Image'),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: AssetRefFieldRow(
            label: 'Normal map',
            value: f.normalTexture,
            extensions: const ['png', 'jpg', 'jpeg', 'webp'],
            onChanged: (p) => change(
              (x) => x.copyWith(normalTexture: p),
              label: 'Normal map',
            ),
          ),
        ),
      ],
      _row(
        'Tint',
        Align(
          alignment: Alignment.centerLeft,
          child: MiniColorField(
            key: const ValueKey('look:tint'),
            color: Color(f.color),
            title: 'Tint',
            showHex: true,
            onPreview: (c) =>
                preview((x) => x.copyWith(color: c.toARGB32()), rebuild: false),
            onPreviewEnd: endPreview,
            onChanged: (c) =>
                change((x) => x.copyWith(color: c.toARGB32()), label: 'Tint'),
          ),
        ),
      ),
      _slider(
        'Opacity',
        f.opacity,
        0,
        1,
        (x, v) => x.copyWith(opacity: v),
        tooltip: 'How much of it shows',
      ),
      _ownOrSet(
        'Roughness',
        f.roughness,
        (x, v) => x.copyWith(roughness: v),
        own: image ? 'Plain' : "Decal's own",
        start: 0.5,
        tooltip: 'How rough it is: 0 a mirror, 1 chalk',
      ),
      _ownOrSet(
        'Metal',
        f.metallic,
        (x, v) => x.copyWith(metallic: v),
        own: image ? 'Plain' : "Decal's own",
        start: 0,
        tooltip: 'How metal it is',
      ),
      if (!custom && (f.roughness >= 0) != (f.metallic >= 0))
        _hint(
          "With one set, the decal's own map is not used: the other is plain "
          '(not metal, fully rough) unless set too.',
        ),
      _slider(
        'Normal strength',
        f.normalStrength,
        0,
        2,
        (x, v) => x.copyWith(normalStrength: v),
        tooltip: 'How strongly its relief shapes the light: 0 flat',
      ),
    ]);
  }

  Widget _shapeCard(DecalFile f) => _card('shape', [
    _pair(
      'Size',
      f.size,
      (x, v) => x.copyWith(size: v),
      unit: 'm',
      min: 0.001,
      decimals: 3,
      tooltip: 'How wide, metres: one, or at random between two',
    ),
    _number(
      'Aspect',
      f.aspect,
      (x, v) => x.copyWith(aspect: v),
      min: 0.01,
      tooltip: 'Height over width: 2 twice as tall as it is wide',
    ),
    _pair(
      'Turn',
      f.rotation,
      (x, v) => x.copyWith(rotation: v),
      unit: '°',
      decimals: 0,
      tooltip:
          'Its turn about the surface, degrees: one (a road arrow) or at '
          'random between two (a bullet hole)',
    ),
    _number(
      'Depth',
      f.depth,
      (x, v) => x.copyWith(depth: v),
      min: 0.001,
      decimals: 3,
      unit: 'm',
      tooltip:
          'How far it reaches into and out of what it lands on: enough to '
          'cover rough ground, short enough not to reach the far side of a '
          'thin wall',
    ),
  ]);

  Widget _lifeCard(DecalFile f) => _card('life', [
    _number(
      'Lifetime',
      f.lifetime,
      (x, v) => x.copyWith(lifetime: v),
      min: 0,
      unit: 's',
      tooltip: 'Seconds it stays; 0 until newer decals push it out',
    ),
    _number(
      'Fade in',
      f.fadeIn,
      (x, v) => x.copyWith(fadeIn: v),
      min: 0,
      unit: 's',
      tooltip:
          'Seconds it takes to appear (one a scene places is there at '
          'once)',
    ),
    _number(
      'Fade out',
      f.fadeOut,
      (x, v) => x.copyWith(fadeOut: v),
      min: 0,
      unit: 's',
      tooltip: 'Seconds it takes to go at the end of its lifetime',
    ),
    if (f.lifetime == 0)
      _hint(
        'With no lifetime it stays until newer decals push it out (past '
        "what a device keeps); then it fades in "
        '${Decals3D.evictFade.toStringAsFixed(2)} s.',
      ),
  ]);

  Widget _surfacesCard(DecalFile f) => _card('surfaces', [
    _pair(
      'Angle fade',
      f.angleFade,
      (x, v) => x.copyWith(angleFade: v),
      unit: '°',
      min: 0,
      max: 180,
      decimals: 0,
      span: true,
      tooltip:
          'Between these angles (its facing against a surface\'s) it fades '
          'out on that surface; past the second it is not laid there: no '
          'smears down the side of a box',
    ),
    _row(
      'On moving',
      Row(
        children: [
          EditorToggle(
            key: const ValueKey('toggle:onMoving'),
            value: f.onMoving,
            label: 'On moving',
            onChanged: (v) =>
                change((x) => x.copyWith(onMoving: v), label: 'On moving'),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              f.onMoving
                  ? 'On moving things too, riding along'
                  : 'Only on what stays put',
              style: _label,
            ),
          ),
        ],
      ),
    ),
    _row(
      'Projected',
      Row(
        children: [
          EditorToggle(
            key: const ValueKey('toggle:projected'),
            value: f.projected,
            label: 'Projected',
            onChanged: (v) =>
                change((x) => x.copyWith(projected: v), label: 'Projected'),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Tooltip(
              message:
                  'On desktops, drawn onto whatever is in its box each frame '
                  '(terrain, batches, any mesh) instead of cut from its '
                  'triangles: it only darkens, and needs a built-in sprite. '
                  'Cut as usual on phones and on moving things',
              child: Text(
                f.projected
                    ? (f.texture.isEmpty
                          ? 'Projected where it can be'
                          : 'Cut: projected needs a built-in sprite')
                    : 'Cut from what it lies on',
                style: _label,
              ),
            ),
          ),
        ],
      ),
    ),
  ]);

  Widget _problems(List<String> wrong) => ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: 160),
    child: Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: EditorTheme.border)),
      ),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 6),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 4),
            child: Text(
              'PROBLEMS (${wrong.length})',
              style: TextStyle(
                color: EditorTheme.textMuted,
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
            ),
          ),
          for (final text in wrong)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 3, 10, 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.warning_amber_rounded,
                      size: 12,
                      color: EditorTheme.warning,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      text,
                      style: TextStyle(
                        color: EditorTheme.warning,
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}
