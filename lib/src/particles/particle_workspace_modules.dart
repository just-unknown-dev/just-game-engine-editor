part of 'particle_workspace.dart';

/// The particle window's cards: every value of the emitter picked —
/// emission, shape, start, forces, over life, collision, sub-emitters,
/// render, trail and quality — or the effect's own (its light, how far it
/// is seen).
extension ParticleWorkspaceModules on ParticleEffectWorkspaceState {
  // Each card's name, and a line on what it holds.
  static const Map<String, (String, String)> _cardText = {
    'emission': (
      'Emission',
      'When and how many particles it lets out, how many live at once and '
          'where they live.',
    ),
    'shape': ('Shape', 'Where particles start, and which way they head.'),
    'start': (
      'Start',
      'Each particle as it is born: how long it lives, how fast, how big, '
          'turned and coloured.',
    ),
    'forces': ('Forces', 'What moves it on: gravity, drag, wind, turbulence.'),
    'overLife': (
      'Over life',
      'How its colour, size and speed change from birth (left) to death '
          '(right), times what it started with.',
    ),
    'collision': ('Collision', 'What particles bounce off.'),
    'subEmitters': (
      'Sub-emitters',
      "Other emitters its particles fire as they are born, die or bounce.",
    ),
    'render': (
      'Render',
      'How each particle is drawn: a quad facing the camera, or a small lit '
          'mesh.',
    ),
    'trail': (
      'Trail',
      'A strip each particle leaves behind it: a tracer, a swipe, a trail of '
          'smoke.',
    ),
    'quality': (
      'Quality',
      'The lowest quality it is shown at: what a phone can leave out.',
    ),
    'effect': (
      'Effect',
      'The whole effect: how long it plays, how far it is seen.',
    ),
    'light': (
      'Light',
      'A light it gives off as it starts: a flash lighting the walls.',
    ),
  };

  Widget _card(String card, List<Widget> rows, {bool emitterCard = true}) {
    final (title, description) = _cardText[card]!;
    final fold = 'particles.$card';
    final e = emitter;
    final changed =
        emitterCard && e != null && ParticleEffectEdits.cardChanged(e, card);
    return MaterialCard(
      key: ValueKey('card:$card'),
      title: title,
      description: description,
      folded: _folds.isFolded(fold),
      onFold: (folded) => _update(() => _folds.set(fold, folded)),
      actions: [
        if (emitterCard)
          EditorIconButton(
            icon: Icons.restart_alt,
            tooltip: 'Back to its defaults',
            iconSize: 14,
            size: 22,
            onTap: changed
                ? () => changeEmitter(
                    (x) => ParticleEffectEdits.resetCard(x, card),
                    label: 'Reset $title',
                  )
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

  // A field as wide as the card, its name above it.
  Widget _wide(String label, Widget field, {String? tooltip}) {
    final name = Text(label, style: InspectorField.labelStyle);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          tooltip == null ? name : Tooltip(message: tooltip, child: name),
          const SizedBox(height: 4),
          field,
        ],
      ),
    );
  }

  Widget _range(
    String label,
    ParticleRange value,
    ParticleEmitterSpec Function(ParticleEmitterSpec e, ParticleRange r) set, {
    String unit = '',
    double? min,
    int decimals = 2,
    String? tooltip,
  }) => _row(
    label,
    tooltip: tooltip,
    ParticleRangeField(
      key: ValueKey('range:$label'),
      range: value,
      unit: unit,
      min: min,
      decimals: decimals,
      onChanged: (r) => changeEmitter((e) => set(e, r), label: label),
    ),
  );

  Widget _number(
    String label,
    double value,
    ParticleEmitterSpec Function(ParticleEmitterSpec e, double v) set, {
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
              changeEmitter(
                (e) => set(e, min == null ? v : math.max(min, v)),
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

  Widget _whole(
    String label,
    int value,
    ParticleEmitterSpec Function(ParticleEmitterSpec e, int v) set, {
    int min = 0,
    int? max,
    String? tooltip,
  }) => _row(
    label,
    tooltip: tooltip,
    MiniNumberField(
      key: ValueKey('whole:$label:$value'),
      value: value.toDouble(),
      fractionDigits: 0,
      onSubmitted: (v) {
        if (!v.isFinite) return;
        var n = math.max(min, v.round());
        if (max != null) n = math.min(max, n);
        changeEmitter((e) => set(e, n), label: label);
      },
    ),
  );

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    ParticleEmitterSpec Function(ParticleEmitterSpec e, double v) set, {
    int decimals = 2,
    String unit = '',
    double? step,
    String? tooltip,
  }) => _row(
    label,
    tooltip: tooltip,
    EditorSlider(
      key: ValueKey('slider:$label'),
      value: value.clamp(min, max).toDouble(),
      min: min,
      max: max,
      step: step ?? (max - min) / 100,
      decimals: decimals,
      unit: unit,
      onChanged: (v) => previewEmitter((e) => set(e, v), rebuild: false),
      onChangeEnd: (v) => changeEmitter((e) => set(e, v), label: label),
    ),
  );

  Widget _toggle(
    String label,
    String text,
    bool value,
    ParticleEmitterSpec Function(ParticleEmitterSpec e, bool v) set,
  ) => _row(
    label,
    Row(
      children: [
        EditorToggle(
          key: ValueKey('toggle:$label'),
          value: value,
          label: text,
          onChanged: (v) => changeEmitter((e) => set(e, v), label: label),
        ),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: _label)),
      ],
    ),
  );

  Widget _choice<T>(
    String label,
    T value,
    List<(T, String)> options,
    ParticleEmitterSpec Function(ParticleEmitterSpec e, T v) set, {
    Map<T, String> tooltips = const {},
  }) => _row(
    label,
    Align(
      alignment: Alignment.centerLeft,
      child: EditorSegmented<T>(
        key: ValueKey('choice:$label'),
        value: value,
        options: options,
        tooltips: tooltips,
        onChanged: (v) => changeEmitter((e) => set(e, v), label: label),
      ),
    ),
  );

  Widget _vector(
    String label,
    (double, double, double) value,
    ParticleEmitterSpec Function(
      ParticleEmitterSpec e,
      (double, double, double) v,
    )
    set, {
    String? tooltip,
  }) => _row(
    label,
    tooltip: tooltip,
    ParticleVectorField(
      key: ValueKey('vector:$label'),
      value: value,
      onChanged: (v) => changeEmitter((e) => set(e, v), label: label),
    ),
  );

  Widget _curve(
    String label,
    ParticleCurve value,
    ParticleEmitterSpec Function(ParticleEmitterSpec e, ParticleCurve c) set, {
    String? tooltip,
  }) => _wide(
    label,
    tooltip: tooltip,
    ParticleCurveEditor(
      key: ValueKey('curve:$label:$_selected'),
      curve: value,
      onPreview: (c) => previewEmitter((e) => set(e, c), rebuild: false),
      onPreviewEnd: endPreview,
      onChanged: (c) => changeEmitter((e) => set(e, c), label: label),
    ),
  );

  Widget _gradient(
    String label,
    ParticleGradient value,
    ParticleEmitterSpec Function(ParticleEmitterSpec e, ParticleGradient g)
    set, {
    String? tooltip,
  }) => _wide(
    label,
    tooltip: tooltip,
    ParticleGradientEditor(
      key: ValueKey('gradient:$label:$_selected'),
      gradient: value,
      title: label,
      onPreview: (g) => previewEmitter((e) => set(e, g), rebuild: false),
      onPreviewEnd: endPreview,
      onChanged: (g) => changeEmitter((e) => set(e, g), label: label),
    ),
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

  // ── The cards ─────────────────────────────────────────────────────────

  Widget _cards() {
    final e = emitter;
    if (e == null) return _effectCards();
    return ListView(
      key: ValueKey('cards:$_selected'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
          child: Row(
            children: [
              Icon(
                Icons.blur_on,
                size: 14,
                color: e.enabled ? EditorTheme.accent : EditorTheme.textMuted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  e.name,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: EditorTheme.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (!e.enabled) Text('Off', style: _label),
            ],
          ),
        ),
        const SizedBox(height: 4),
        _emissionCard(e),
        _shapeCard(e),
        _startCard(e),
        _forcesCard(e),
        _overLifeCard(e),
        _collisionCard(e),
        _subEmittersCard(e),
        _renderCard(e),
        _trailCard(e),
        _qualityCard(e),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _emissionCard(ParticleEmitterSpec e) => _card('emission', [
    _choice<bool>(
      'Emits',
      e.triggeredOnly,
      const [(false, 'By itself'), (true, 'When fired')],
      (x, v) => x.copyWith(triggeredOnly: v),
      tooltips: const {
        false: 'Lets particles out as its rate and bursts say',
        true: "Only when another emitter's particles fire it (a sub-emitter)",
      },
    ),
    if (!e.triggeredOnly) ...[
      _number(
        'Duration',
        e.duration,
        (x, v) => x.copyWith(duration: v),
        min: 0,
        unit: 's',
        tooltip: 'One cycle: how long it lets particles out',
      ),
      _toggle(
        'Loop',
        'Another cycle when one ends',
        e.loop,
        (x, v) => x.copyWith(loop: v),
      ),
      if (e.loop)
        _toggle(
          'Prewarm',
          'Starts as if a cycle had run',
          e.prewarm,
          (x, v) => x.copyWith(prewarm: v),
        ),
      _range(
        'Delay',
        e.delay,
        (x, r) => x.copyWith(delay: r),
        unit: 's',
        min: 0,
        tooltip: 'Seconds before it starts',
      ),
      _range(
        'Rate',
        e.rate,
        (x, r) => x.copyWith(rate: r),
        unit: '/s',
        min: 0,
        decimals: 1,
        tooltip: 'Particles a second while it emits',
      ),
      _number(
        'Over distance',
        e.rateOverDistance,
        (x, v) => x.copyWith(rateOverDistance: v),
        min: 0,
        unit: '/m',
        tooltip: 'Particles a metre the effect moves: a trail',
      ),
      _bursts(e),
    ],
    _whole(
      'Most alive',
      e.maxParticles,
      (x, v) => x.copyWith(maxParticles: v),
      min: 1,
      max: 100000,
      tooltip: 'The most of its particles alive at once',
    ),
    _choice<ParticleSpace>(
      'Space',
      e.space,
      const [(ParticleSpace.world, 'World'), (ParticleSpace.local, 'Local')],
      (x, v) => x.copyWith(space: v),
      tooltips: const {
        ParticleSpace.world:
            'They stay where they were let go as the effect moves on: smoke, '
            'sparks',
        ParticleSpace.local: 'They move with the effect: a flame on a torch',
      },
    ),
  ]);

  Widget _bursts(ParticleEmitterSpec e) {
    ParticleEmitterSpec withBurst(
      ParticleEmitterSpec x,
      int i,
      ParticleBurst b,
    ) => x.copyWith(bursts: [...x.bursts]..[i] = b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 6, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  e.bursts.isEmpty
                      ? 'Bursts: none'
                      : 'Bursts (${e.bursts.length})',
                  style: InspectorField.labelStyle,
                ),
              ),
              EditorButton(
                key: const ValueKey('burst:add'),
                label: 'Add burst',
                icon: Icons.add,
                kind: EditorButtonKind.ghost,
                onPressed: () => changeEmitter(
                  (x) => x.copyWith(
                    bursts: [
                      ...x.bursts,
                      ParticleBurst(
                        time: x.bursts.isEmpty
                            ? 0
                            : math.min(x.duration, x.bursts.last.time + 0.1),
                      ),
                    ],
                  ),
                  label: 'Add burst',
                ),
              ),
            ],
          ),
        ),
        for (var i = 0; i < e.bursts.length; i++)
          _subBlock(
            'Burst ${i + 1}',
            onRemove: () => changeEmitter(
              (x) => x.copyWith(bursts: [...x.bursts]..removeAt(i)),
              label: 'Remove burst',
            ),
            children: [
              _number(
                'At',
                e.bursts[i].time,
                (x, v) => withBurst(x, i, x.bursts[i].copyWith(time: v)),
                min: 0,
                unit: 's',
                tooltip: 'Seconds into each cycle',
              ),
              _range(
                'Count',
                e.bursts[i].count,
                (x, r) => withBurst(x, i, x.bursts[i].copyWith(count: r)),
                min: 0,
                decimals: 0,
              ),
              _whole(
                'Times',
                e.bursts[i].cycles,
                (x, v) => withBurst(x, i, x.bursts[i].copyWith(cycles: v)),
                tooltip: 'How many times; 0 until the cycle ends',
              ),
              if (e.bursts[i].cycles != 1)
                _number(
                  'Every',
                  e.bursts[i].interval,
                  (x, v) => withBurst(x, i, x.bursts[i].copyWith(interval: v)),
                  min: 0,
                  unit: 's',
                ),
              _slider(
                'Chance',
                e.bursts[i].probability,
                0,
                1,
                (x, v) => withBurst(x, i, x.bursts[i].copyWith(probability: v)),
              ),
            ],
          ),
      ],
    );
  }

  // A burst, a sub-emitter: its rows framed, with a way to take it away.
  Widget _subBlock(
    String title, {
    required VoidCallback onRemove,
    required List<Widget> children,
  }) => Container(
    margin: const EdgeInsets.fromLTRB(10, 4, 10, 2),
    padding: const EdgeInsets.only(bottom: 4),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(4),
      border: Border.all(
        color: EditorTheme.textPrimary.withValues(alpha: 0.08),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 2, 2, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: EditorTheme.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ),
              EditorIconButton(
                icon: Icons.close,
                tooltip: 'Take it away',
                iconSize: 12,
                size: 20,
                onTap: onRemove,
              ),
            ],
          ),
        ),
        ...children,
      ],
    ),
  );

  static const Map<ParticleShapeKind, String> _shapeDetail = {
    ParticleShapeKind.point: 'At the origin, heading forward',
    ParticleShapeKind.sphere: 'In a ball, heading out',
    ParticleShapeKind.hemisphere: 'In the forward half of a ball, heading out',
    ParticleShapeKind.cone: 'On a disc, heading out within an angle of forward',
    ParticleShapeKind.box: 'In a box, heading forward',
    ParticleShapeKind.circle: 'On a ring across forward, heading out',
    ParticleShapeKind.edge: 'Along a line across the effect, heading forward',
  };

  Widget _shapeCard(ParticleEmitterSpec e) {
    final s = e.shape;
    ParticleEmitterSpec shape(
      ParticleEmitterSpec x,
      ParticleShapeSpec Function(ParticleShapeSpec s) change,
    ) => x.copyWith(shape: change(x.shape));
    final round = switch (s.kind) {
      ParticleShapeKind.sphere ||
      ParticleShapeKind.hemisphere ||
      ParticleShapeKind.cone ||
      ParticleShapeKind.circle => true,
      _ => false,
    };
    return _card('shape', [
      _row(
        'Shape',
        EditorDropdown<ParticleShapeKind>(
          key: const ValueKey('shape:kind'),
          value: s.kind,
          tooltip: 'Where particles start',
          options: [
            for (final k in ParticleShapeKind.values)
              EditorDropdownOption(
                value: k,
                label: _title(k.name),
                detail: _shapeDetail[k],
              ),
          ],
          onChanged: (k) => changeEmitter(
            (x) => shape(x, (s) => s.copyWith(kind: k)),
            label: 'Shape',
          ),
        ),
      ),
      if (round)
        _number(
          'Radius',
          s.radius,
          (x, v) => shape(x, (s) => s.copyWith(radius: v)),
          min: 0,
          decimals: 3,
          unit: 'm',
        ),
      if (round)
        _slider(
          'Thickness',
          s.thickness,
          0,
          1,
          (x, v) => shape(x, (s) => s.copyWith(thickness: v)),
          tooltip:
              'How far in from its outside they start: 0 the surface '
              'only, 1 anywhere inside',
        ),
      if (s.kind == ParticleShapeKind.cone)
        _slider(
          'Angle',
          s.angle,
          0,
          90,
          (x, v) => shape(x, (s) => s.copyWith(angle: v)),
          decimals: 0,
          step: 1,
          unit: '°',
          tooltip: 'How far from forward they spread',
        ),
      if (round)
        _slider(
          'Arc',
          s.arc,
          0,
          360,
          (x, v) => shape(x, (s) => s.copyWith(arc: v)),
          decimals: 0,
          step: 1,
          unit: '°',
          tooltip: 'How much of the way round forward is used',
        ),
      if (s.kind == ParticleShapeKind.box)
        _vector('Size', s.size, (x, v) => shape(x, (s) => s.copyWith(size: v))),
      if (s.kind == ParticleShapeKind.edge)
        _number(
          'Length',
          s.length,
          (x, v) => shape(x, (s) => s.copyWith(length: v)),
          min: 0,
          unit: 'm',
        ),
      _vector(
        'Offset',
        s.offset,
        (x, v) => shape(x, (s) => s.copyWith(offset: v)),
        tooltip: 'Where it sits in the effect, metres (+Z forward)',
      ),
      _vector(
        'Turn',
        s.rotation,
        (x, v) => shape(x, (s) => s.copyWith(rotation: v)),
        tooltip: 'Degrees about x, y then z',
      ),
      _slider(
        'Random heading',
        s.randomDirection,
        0,
        1,
        (x, v) => shape(x, (s) => s.copyWith(randomDirection: v)),
        tooltip: 'How far each heading is pulled toward any way at all',
      ),
    ]);
  }

  Widget _startCard(ParticleEmitterSpec e) => _card('start', [
    _range(
      'Lifetime',
      e.lifetime,
      (x, r) => x.copyWith(lifetime: r),
      unit: 's',
      min: 0.001,
      decimals: 3,
    ),
    _range(
      'Speed',
      e.speed,
      (x, r) => x.copyWith(speed: r),
      unit: 'm/s',
      tooltip: 'How fast each starts, the way the shape heads it',
    ),
    _range(
      'Size',
      e.size,
      (x, r) => x.copyWith(size: r),
      unit: 'm',
      min: 0,
      decimals: 3,
      tooltip: 'How big each starts, metres across',
    ),
    _range(
      'Aspect',
      e.aspect,
      (x, r) => x.copyWith(aspect: r),
      min: 0.01,
      tooltip: 'Height over width',
    ),
    _range(
      'Turn',
      e.rotation,
      (x, r) => x.copyWith(rotation: r),
      unit: '°',
      decimals: 0,
      tooltip: 'Its turn at birth: 0 – 360 for any',
    ),
    _range(
      'Spin',
      e.spin,
      (x, r) => x.copyWith(spin: r),
      unit: '°/s',
      decimals: 0,
    ),
    _gradient(
      'Colour',
      e.color,
      (x, g) => x.copyWith(color: g),
      tooltip: 'Each is born a colour picked at random along this',
    ),
    _range(
      'Brightness',
      e.intensity,
      (x, r) => x.copyWith(intensity: r),
      min: 0,
      tooltip: 'Above 1 glows (bloom)',
    ),
  ]);

  Widget _forcesCard(ParticleEmitterSpec e) => _card('forces', [
    _range(
      'Gravity',
      e.gravity,
      (x, r) => x.copyWith(gravity: r),
      tooltip: '1 pulls down at 9.81 m/s²; below 0 lifts (smoke, flames)',
    ),
    _number(
      'Drag',
      e.drag,
      (x, v) => x.copyWith(drag: v),
      min: 0,
      unit: '/s',
      tooltip: 'How quickly it slows',
    ),
    _vector(
      'Wind',
      e.force,
      (x, v) => x.copyWith(force: v),
      tooltip: 'A steady push in the world, m/s² (+Y is down)',
    ),
    _slider(
      'Inherit velocity',
      e.inheritVelocity,
      0,
      1,
      (x, v) => x.copyWith(inheritVelocity: v),
      tooltip: "The share of the effect's own velocity each starts with",
    ),
    _number(
      'Turbulence',
      e.noise.strength,
      (x, v) => x.copyWith(noise: x.noise.copyWith(strength: v)),
      min: 0,
      unit: 'm/s²',
      tooltip: 'How hard smooth noise pushes it about; 0 for none',
    ),
    if (e.noise.strength > 0) ...[
      _number(
        'Frequency',
        e.noise.frequency,
        (x, v) => x.copyWith(noise: x.noise.copyWith(frequency: v)),
        min: 0,
        unit: '/m',
        tooltip: 'How fine the noise is: changes per metre',
      ),
      _number(
        'Drift',
        e.noise.scroll,
        (x, v) => x.copyWith(noise: x.noise.copyWith(scroll: v)),
        unit: '/s',
        tooltip: 'How fast the noise changes where it is',
      ),
    ],
  ]);

  Widget _overLifeCard(ParticleEmitterSpec e) => _card('overLife', [
    _gradient(
      'Colour',
      e.colorOverLife,
      (x, g) => x.copyWith(colorOverLife: g),
      tooltip: 'Times its colour at birth; its alpha fades it',
    ),
    _curve(
      'Size',
      e.sizeOverLife,
      (x, c) => x.copyWith(sizeOverLife: c),
      tooltip: 'Times its size at birth',
    ),
    _curve(
      'Speed',
      e.speedOverLife,
      (x, c) => x.copyWith(speedOverLife: c),
      tooltip: 'A share of its speed: 0 stops it',
    ),
  ]);

  Widget _collisionCard(ParticleEmitterSpec e) {
    final c = e.collision;
    ParticleEmitterSpec set(
      ParticleEmitterSpec x,
      ParticleCollisionSpec Function(ParticleCollisionSpec c) change,
    ) => x.copyWith(collision: change(x.collision));
    return _card('collision', [
      _choice<ParticleCollisionMode>(
        'Bounces off',
        c.mode,
        const [
          (ParticleCollisionMode.none, 'Nothing'),
          (ParticleCollisionMode.surface, 'Surface'),
          (ParticleCollisionMode.ground, 'Ground'),
          (ParticleCollisionMode.world, 'World'),
        ],
        (x, v) => set(x, (c) => c.copyWith(mode: v)),
        tooltips: const {
          ParticleCollisionMode.surface:
              "The plane through the effect's origin, facing its forward: the "
              'wall a shot hit',
          ParticleCollisionMode.ground:
              'The ground under the effect (in the preview, the grid)',
          ParticleCollisionMode.world:
              'Anything with a 3-D physics body, found by rays (in the '
              'preview, the grid)',
        },
      ),
      if (c.mode == ParticleCollisionMode.world) ...[
        _row(
          'Layers',
          MiniTextField(
            key: ValueKey('collision:layers:${c.layers}'),
            value: c.layers.toRadixString(2).padLeft(16, '0'),
            hint: 'one bit a layer',
            onSubmitted: (text) {
              final v = int.tryParse(text.trim(), radix: 2);
              if (v == null) return;
              changeEmitter(
                (x) => set(x, (c) => c.copyWith(layers: v & 0xFFFF)),
                label: 'Layers',
              );
            },
          ),
          tooltip:
              'The physics layers hit, one bit each, layer 0 on the '
              'right',
        ),
        _hint(
          e.space == ParticleSpace.local
              ? "Its particles live in the effect's own space: world "
                    'collision needs world space (Emission card).'
              : 'Each step a few rays are cast, shared by every such '
                    'particle in turn (64 a step at high quality, 24 at '
                    'medium, 12 at low): the cost stays the same however '
                    'many there are.',
          warn: e.space == ParticleSpace.local,
        ),
      ],
      if (c.mode != ParticleCollisionMode.none) ...[
        _slider(
          'Bounce',
          c.bounce,
          0,
          1,
          (x, v) => set(x, (c) => c.copyWith(bounce: v)),
          tooltip: 'The share of its speed into the plane kept',
        ),
        _slider(
          'Friction',
          c.friction,
          0,
          1,
          (x, v) => set(x, (c) => c.copyWith(friction: v)),
          tooltip: 'The share of its speed along the plane lost',
        ),
        _slider(
          'Life lost',
          c.lifeLoss,
          0,
          1,
          (x, v) => set(x, (c) => c.copyWith(lifeLoss: v)),
          tooltip: 'The share of its whole life lost each bounce',
        ),
      ],
    ]);
  }

  Widget _subEmittersCard(ParticleEmitterSpec e) {
    final f = drawn;
    final others = [
      for (final o in f.emitters)
        if (!identical(o, e)) o.name,
    ];
    ParticleEmitterSpec withSub(
      ParticleEmitterSpec x,
      int i,
      ParticleSubEmitterSpec s,
    ) => x.copyWith(subEmitters: [...x.subEmitters]..[i] = s);
    return _card('subEmitters', [
      for (var i = 0; i < e.subEmitters.length; i++)
        _subEmitter(e, i, others, withSub),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: Align(
          alignment: Alignment.centerLeft,
          child: EditorButton(
            key: const ValueKey('sub:add'),
            label: 'Add sub-emitter',
            icon: Icons.add,
            kind: EditorButtonKind.ghost,
            onPressed: () => _addSubEmitter(e),
          ),
        ),
      ),
    ]);
  }

  Widget _subEmitter(
    ParticleEmitterSpec e,
    int i,
    List<String> others,
    ParticleEmitterSpec Function(
      ParticleEmitterSpec x,
      int i,
      ParticleSubEmitterSpec s,
    )
    withSub,
  ) {
    final s = e.subEmitters[i];
    final target = drawn.emitterNamed(s.emitter);
    return _subBlock(
      'Fires ${s.emitter.isEmpty ? '…' : s.emitter}',
      onRemove: () => changeEmitter(
        (x) => x.copyWith(subEmitters: [...x.subEmitters]..removeAt(i)),
        label: 'Remove sub-emitter',
      ),
      children: [
        _row(
          'Emitter',
          EditorDropdown<String>(
            key: ValueKey('sub:$i:emitter'),
            value: others.contains(s.emitter) ? s.emitter : null,
            hint: s.emitter.isEmpty ? 'Pick one' : '${s.emitter} (missing)',
            options: [
              for (final name in others)
                EditorDropdownOption(
                  value: name,
                  label: name,
                  detail: drawn.emitterNamed(name)?.triggeredOnly ?? false
                      ? 'Fired by others'
                      : 'Emits by itself too',
                ),
            ],
            onChanged: (name) => changeEmitter(
              (x) => withSub(x, i, x.subEmitters[i].copyWith(emitter: name)),
              label: 'Sub-emitter',
            ),
          ),
        ),
        if (target != null && !target.triggeredOnly)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${target.name} lets particles out by itself too.',
                    style: TextStyle(
                      color: EditorTheme.warning,
                      fontSize: 10.5,
                    ),
                  ),
                ),
                EditorButton(
                  label: 'Fired only',
                  kind: EditorButtonKind.ghost,
                  onPressed: () {
                    final at = effect.emitters.indexWhere(
                      (o) => o.name == target.name,
                    );
                    if (at < 0) return;
                    edit(
                      ParticleEffectEdits.replace(
                        effect,
                        at,
                        effect.emitters[at].copyWith(triggeredOnly: true),
                      ),
                      label: 'Fired only',
                    );
                  },
                ),
              ],
            ),
          ),
        _choice<ParticleSubEmitterTrigger>('When', s.trigger, const [
          (ParticleSubEmitterTrigger.birth, 'Born'),
          (ParticleSubEmitterTrigger.death, 'Dies'),
          (ParticleSubEmitterTrigger.collision, 'Bounces'),
        ], (x, v) => withSub(x, i, x.subEmitters[i].copyWith(trigger: v))),
        _range(
          'Count',
          s.count,
          (x, r) => withSub(x, i, x.subEmitters[i].copyWith(count: r)),
          min: 0,
          decimals: 0,
          tooltip: 'Particles each time',
        ),
        _slider(
          'Chance',
          s.probability,
          0,
          1,
          (x, v) => withSub(x, i, x.subEmitters[i].copyWith(probability: v)),
        ),
        _toggle(
          'Colour',
          'Takes the colour of the one that fired it',
          s.inheritColor,
          (x, v) => withSub(x, i, x.subEmitters[i].copyWith(inheritColor: v)),
        ),
        _slider(
          'Velocity',
          s.inheritVelocity,
          0,
          1,
          (x, v) =>
              withSub(x, i, x.subEmitters[i].copyWith(inheritVelocity: v)),
          tooltip: "The share of the firing particle's velocity it starts with",
        ),
      ],
    );
  }

  // A sub-emitter firing an emitter fired by others, or — with none — a
  // new one made for it: one undo step.
  void _addSubEmitter(ParticleEmitterSpec e) {
    final i = _selected;
    final f = effect;
    final fired = [
      for (final o in f.emitters)
        if (o.triggeredOnly && !identical(o, f.emitters[i])) o.name,
    ];
    if (fired.isNotEmpty) {
      changeEmitter(
        (x) => x.copyWith(
          subEmitters: [
            ...x.subEmitters,
            ParticleSubEmitterSpec(emitter: fired.first),
          ],
        ),
        label: 'Add sub-emitter',
      );
      return;
    }
    final name = ParticleEffectEdits.uniqueName(f, '${e.name} sub');
    var next = ParticleEffectEdits.replace(
      f,
      i,
      f.emitters[i].copyWith(
        subEmitters: [
          ...f.emitters[i].subEmitters,
          ParticleSubEmitterSpec(emitter: name),
        ],
      ),
    );
    next = ParticleEffectEdits.add(
      next,
      ParticleEmitterSpec(
        name: name,
        triggeredOnly: true,
        maxParticles: 60,
        lifetime: const ParticleRange(0.2, 0.4),
        speed: const ParticleRange(0.2, 0.6),
        size: const ParticleRange(0.03, 0.05),
        shape: const ParticleShapeSpec(
          kind: ParticleShapeKind.sphere,
          radius: 0,
        ),
        colorOverLife: const ParticleGradient([
          (0, 0xFFFFFFFF),
          (1, 0x00FFFFFF),
        ]),
      ),
      at: i + 1,
    );
    edit(next, label: 'Add sub-emitter');
  }

  Widget _renderCard(ParticleEmitterSpec e) {
    final r = e.render;
    final image = r.texture.isNotEmpty;
    ParticleEmitterSpec set(
      ParticleEmitterSpec x,
      ParticleRenderSpec Function(ParticleRenderSpec r) change,
    ) => x.copyWith(render: change(x.render));
    ParticleEmitterSpec sheet(
      ParticleEmitterSpec x,
      ParticleSheetSpec Function(ParticleSheetSpec s) change,
    ) => set(x, (r) => r.copyWith(sheet: change(r.sheet)));
    final mesh = r.mesh;
    final drawnAs = _row(
      'Drawn as',
      Align(
        alignment: Alignment.centerLeft,
        child: EditorSegmented<bool>(
          key: const ValueKey('render:mesh'),
          value: mesh != null,
          options: const [(false, 'Quads'), (true, 'Meshes')],
          tooltips: const {
            false: 'A sprite on a quad each: sparks, smoke, flashes',
            true: 'A small lit mesh each: debris, shell casings',
          },
          onChanged: (v) => changeEmitter(
            (x) => set(
              x,
              (r) => v
                  ? r.copyWith(mesh: const ParticleMeshSpec())
                  : r.copyWith(clearMesh: true),
            ),
            label: v ? 'Draw as meshes' : 'Draw as quads',
          ),
        ),
      ),
    );
    if (mesh != null) return _card('render', [drawnAs, ..._meshRows(mesh)]);
    return _card('render', [
      drawnAs,
      _row(
        'Drawn with',
        Align(
          alignment: Alignment.centerLeft,
          child: EditorSegmented<bool>(
            key: const ValueKey('render:source'),
            value: image || _imagePicked,
            options: const [(false, 'Built-in sprite'), (true, 'Image')],
            tooltips: const {
              false: 'A shape the engine makes: no file to ship',
              true: "A project image, or a flipbook's frames",
            },
            onChanged: (v) {
              if (!v) {
                _update(() => _imagePicked = false);
                if (image) {
                  changeEmitter(
                    (x) => set(x, (r) => r.copyWith(texture: '')),
                    label: 'Built-in sprite',
                  );
                }
              } else {
                _update(() => _imagePicked = true);
              }
            },
          ),
        ),
      ),
      if (!(image || _imagePicked))
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
          child: ParticleSpriteGrid(
            sprite: r.sprite,
            onChanged: (name) => changeEmitter(
              (x) => set(x, (r) => r.copyWith(sprite: name)),
              label: 'Sprite',
            ),
          ),
        )
      else ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: AssetRefFieldRow(
            label: 'Image',
            value: r.texture,
            extensions: const ['png', 'jpg', 'jpeg', 'webp'],
            onChanged: (p) => changeEmitter(
              (x) => set(x, (r) => r.copyWith(texture: p)),
              label: 'Image',
            ),
          ),
        ),
        if (image) ...[
          _whole(
            'Columns',
            r.sheet.columns,
            (x, v) => sheet(x, (s) => s.copyWith(columns: v)),
            min: 1,
            max: 64,
            tooltip: "A flipbook's frames across",
          ),
          _whole(
            'Rows',
            r.sheet.rows,
            (x, v) => sheet(x, (s) => s.copyWith(rows: v)),
            min: 1,
            max: 64,
          ),
          if (!r.sheet.isSingle) ...[
            _whole(
              'Frames',
              r.sheet.frames,
              (x, v) => sheet(x, (s) => s.copyWith(frames: v)),
              tooltip: 'Frames used, row by row from the top left; 0 for all',
            ),
            _choice<ParticleSheetMode>('Played', r.sheet.mode, const [
              (ParticleSheetMode.overLifetime, 'Over life'),
              (ParticleSheetMode.fps, 'At a rate'),
              (ParticleSheetMode.random, 'One at random'),
            ], (x, v) => sheet(x, (s) => s.copyWith(mode: v))),
            if (r.sheet.mode == ParticleSheetMode.fps)
              _number(
                'Rate',
                r.sheet.fps,
                (x, v) => sheet(x, (s) => s.copyWith(fps: v)),
                min: 0,
                unit: 'fps',
              ),
            if (r.sheet.mode == ParticleSheetMode.overLifetime)
              _number(
                'Times through',
                r.sheet.cycles,
                (x, v) => sheet(x, (s) => s.copyWith(cycles: v)),
                min: 0,
              ),
            _toggle(
              'Random start',
              'Each starts on a frame at random',
              r.sheet.randomStart,
              (x, v) => sheet(x, (s) => s.copyWith(randomStart: v)),
            ),
          ],
        ],
      ],
      _choice<ParticleFacing>(
        'Facing',
        r.facing,
        const [
          (ParticleFacing.billboard, 'Camera'),
          (ParticleFacing.stretched, 'Stretched'),
          (ParticleFacing.flat, 'Flat'),
        ],
        (x, v) => set(x, (r) => r.copyWith(facing: v)),
        tooltips: const {
          ParticleFacing.billboard: 'Facing the camera',
          ParticleFacing.stretched:
              'Facing the camera, long along the way it moves: sparks, rain',
          ParticleFacing.flat:
              "Lying across the effect's forward: a ring on the ground",
        },
      ),
      if (r.facing == ParticleFacing.stretched) ...[
        _number(
          'Tail',
          r.speedScale,
          (x, v) => set(x, (r) => r.copyWith(speedScale: v)),
          min: 0,
          decimals: 3,
          unit: 's',
          tooltip: 'How long its tail is for its speed: seconds of travel',
        ),
        _number(
          'Length',
          r.lengthScale,
          (x, v) => set(x, (r) => r.copyWith(lengthScale: v)),
          min: 0,
          tooltip: 'Its length besides the tail, times its size',
        ),
      ],
      _choice<ParticleBlend>(
        'Blend',
        r.blend,
        const [
          (ParticleBlend.additive, 'Added (light)'),
          (ParticleBlend.alpha, 'Over (alpha)'),
        ],
        (x, v) => set(x, (r) => r.copyWith(blend: v)),
        tooltips: const {
          ParticleBlend.additive:
              'Light added: fire, sparks, flashes — never darkens',
          ParticleBlend.alpha: 'Laid over by its alpha: smoke, dust',
        },
      ),
      _slider(
        'Softness',
        r.softness,
        0,
        2,
        (x, v) => set(x, (r) => r.copyWith(softness: v)),
        unit: 'm',
        tooltip:
            'How far it fades out before what is behind it: smoke meeting '
            'the ground without a hard line',
      ),
      if (r.softness > 0)
        _hint(
          _sim.quality == ParticleQualityLevel.high
              ? 'Soft at high quality only: the renderer draws the '
                    "scene's depth once more for it (about one draw call "
                    'per opaque mesh). Phones show a hard edge.'
              : 'Hard in the preview: soft particles show at high quality '
                    'only.',
          warn: _sim.quality != ParticleQualityLevel.high,
        ),
    ]);
  }

  /// The render card's rows for particles drawn as [mesh].
  List<Widget> _meshRows(ParticleMeshSpec mesh) {
    ParticleEmitterSpec set(
      ParticleEmitterSpec x,
      ParticleMeshSpec Function(ParticleMeshSpec m) change,
    ) => x.copyWith(
      render: x.render.copyWith(
        mesh: change(x.render.mesh ?? const ParticleMeshSpec()),
      ),
    );
    final model = !mesh.isBuiltIn || _modelPicked;
    return [
      _row(
        'Mesh from',
        Align(
          alignment: Alignment.centerLeft,
          child: EditorSegmented<bool>(
            key: const ValueKey('mesh:source'),
            value: model,
            options: const [(false, 'Built-in'), (true, 'Model')],
            tooltips: const {
              false: 'A mesh the engine makes: no file to ship',
              true: "One of a model file's meshes, in its own material",
            },
            onChanged: (v) {
              _update(() => _modelPicked = v);
              if (!v && !mesh.isBuiltIn) {
                changeEmitter(
                  (x) => set(x, (m) => m.copyWith(model: '', mesh: 'chunk')),
                  label: 'Built-in mesh',
                );
              }
            },
          ),
        ),
      ),
      if (!model) ...[
        _row(
          'Mesh',
          Align(
            alignment: Alignment.centerLeft,
            child: EditorSegmented<String>(
              key: const ValueKey('mesh:builtIn'),
              value: ParticleMesh.named(mesh.mesh)?.name ?? 'chunk',
              options: [
                for (final m in ParticleMesh.values) (m.name, _title(m.name)),
              ],
              onChanged: (v) => changeEmitter(
                (x) => set(x, (m) => m.copyWith(mesh: v)),
                label: 'Mesh',
              ),
            ),
          ),
        ),
        _row(
          'Colour',
          Align(
            alignment: Alignment.centerLeft,
            child: MiniColorField(
              key: ValueKey('mesh:colour:${mesh.color}'),
              color: Color(mesh.color),
              title: 'Mesh colour',
              onPreview: (c) => previewEmitter(
                (x) => set(x, (m) => m.copyWith(color: c.toARGB32())),
                rebuild: false,
              ),
              onPreviewEnd: endPreview,
              onChanged: (c) => changeEmitter(
                (x) => set(x, (m) => m.copyWith(color: c.toARGB32())),
                label: 'Mesh colour',
              ),
            ),
          ),
        ),
        _slider(
          'Metallic',
          mesh.metallic,
          0,
          1,
          (x, v) => set(x, (m) => m.copyWith(metallic: v)),
        ),
        _slider(
          'Roughness',
          mesh.roughness,
          0,
          1,
          (x, v) => set(x, (m) => m.copyWith(roughness: v)),
        ),
      ] else ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: AssetRefFieldRow(
            label: 'Model',
            value: mesh.model,
            extensions: const ['glb', 'gltf'],
            onChanged: (p) => changeEmitter(
              (x) => set(x, (m) => m.copyWith(model: p)),
              label: 'Mesh model',
            ),
          ),
        ),
        _row(
          'Mesh name',
          MiniTextField(
            key: ValueKey('mesh:name:${mesh.mesh}'),
            value: mesh.isBuiltIn ? '' : mesh.mesh,
            hint: 'its first mesh',
            onSubmitted: (v) => changeEmitter(
              (x) => set(x, (m) => m.copyWith(mesh: v.trim())),
              label: 'Mesh name',
            ),
          ),
          tooltip: "One of the model's meshes, by name; its first when empty",
        ),
      ],
      _vector(
        'Turns about',
        mesh.axis,
        (x, v) => set(x, (m) => m.copyWith(axis: v)),
        tooltip:
            "The axis it spins about, in the effect's space; 0, 0, 0 for "
            'one at random each',
      ),
      _toggle(
        'Shadows',
        'Casts shadows (a draw call more per mesh)',
        mesh.castShadows,
        (x, v) => set(x, (m) => m.copyWith(castShadows: v)),
      ),
      _hint(
        'Each is as large across as its size, turned by its rotation and '
        'spin, lit by the scene. Every particle on one mesh is one draw '
        'call; colour over life does not apply — shrink them with Size '
        'over life instead.',
      ),
    ];
  }

  Widget _trailCard(ParticleEmitterSpec e) {
    final t = e.trail;
    ParticleEmitterSpec set(
      ParticleEmitterSpec x,
      ParticleTrailSpec Function(ParticleTrailSpec t) change,
    ) => x.copyWith(trail: change(x.trail ?? const ParticleTrailSpec()));
    return _card('trail', [
      _row(
        'Trail',
        Row(
          children: [
            EditorToggle(
              key: const ValueKey('trail:on'),
              value: t != null,
              label: 'Leaves a trail',
              onChanged: (on) => changeEmitter(
                (x) => on
                    ? x.copyWith(trail: const ParticleTrailSpec())
                    : x.copyWith(clearTrail: true),
                label: on ? 'Add trail' : 'Remove trail',
              ),
            ),
            const SizedBox(width: 6),
            Expanded(child: Text('Leaves a trail', style: _label)),
          ],
        ),
      ),
      if (t != null) ...[
        _number(
          'Lasts',
          t.lifetime,
          (x, v) => set(x, (t) => t.copyWith(lifetime: v)),
          min: 0,
          decimals: 3,
          unit: 's',
          tooltip: 'How long each of its points stays: its length, in time',
        ),
        _number(
          'Point every',
          t.minDistance,
          (x, v) => set(x, (t) => t.copyWith(minDistance: v)),
          min: 0,
          decimals: 3,
          unit: 'm',
          tooltip: 'How far its particle moves before it takes a new point',
        ),
        _whole(
          'Points',
          t.maxPoints,
          (x, v) => set(x, (t) => t.copyWith(maxPoints: v)),
          min: 2,
          max: 64,
          tooltip: 'The most points it keeps: how smooth its bends are',
        ),
        _curve(
          'Width along it',
          t.width,
          (x, c) => set(x, (t) => t.copyWith(width: c)),
          tooltip:
              'From its particle (left) to its end (right), times the '
              "particle's size",
        ),
        _gradient(
          'Colour along it',
          t.color,
          (x, g) => set(x, (t) => t.copyWith(color: g)),
          tooltip: "From its particle to its end, times the particle's colour",
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
          child: ParticleSpriteGrid(
            sprite: t.texture.isEmpty ? t.sprite : '',
            onChanged: (name) => changeEmitter(
              (x) => set(x, (t) => t.copyWith(sprite: name, texture: '')),
              label: 'Trail sprite',
            ),
          ),
        ),
        _hint("A built-in sprite's middle row is laid across the strip."),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: AssetRefFieldRow(
            label: 'Or an image',
            value: t.texture,
            extensions: const ['png', 'jpg', 'jpeg', 'webp'],
            onChanged: (p) => changeEmitter(
              (x) => set(x, (t) => t.copyWith(texture: p)),
              label: 'Trail image',
            ),
          ),
        ),
        _toggle(
          'Particle',
          'Drawn as well as its trail',
          t.drawParticle,
          (x, v) => set(x, (t) => t.copyWith(drawParticle: v)),
        ),
      ],
    ]);
  }

  Widget _qualityCard(ParticleEmitterSpec e) {
    final shownNow = e.minQuality.index <= _sim.quality.index;
    return _card('quality', [
      _choice<ParticleQualityLevel>(
        'Shown from',
        e.minQuality,
        const [
          (ParticleQualityLevel.low, 'Low'),
          (ParticleQualityLevel.medium, 'Medium'),
          (ParticleQualityLevel.high, 'High'),
        ],
        (x, v) => x.copyWith(minQuality: v),
        tooltips: const {
          ParticleQualityLevel.low: 'Always shown',
          ParticleQualityLevel.medium: 'Left out on low-end phones and the web',
          ParticleQualityLevel.high: 'Desktops and consoles only: the extras',
        },
      ),
      _hint(
        shownNow
            ? 'Shown in the preview (${_sim.quality.name} quality).'
            : 'Hidden in the preview: it shows at ${_sim.quality.name} '
                  'quality only from ${e.minQuality.name}.',
        warn: !shownNow,
      ),
    ]);
  }

  // ── The effect's own ──────────────────────────────────────────────────

  Widget _effectCards() {
    final f = drawn;
    final light = f.light;
    final length = f.length;
    void setLight(
      ParticleLightSpec Function(ParticleLightSpec l) change,
      String label,
    ) {
      final l = effect.light;
      if (l == null) return;
      edit(effect.copyWith(light: change(l)), label: label);
    }

    void previewLight(ParticleLightSpec Function(ParticleLightSpec l) change) {
      preview(
        (f) => f.light == null ? f : f.copyWith(light: change(f.light!)),
        rebuild: false,
      );
    }

    return ListView(
      key: const ValueKey('cards:effect'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
          child: Text(
            'Effect',
            style: TextStyle(
              color: EditorTheme.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(height: 4),
        _card('effect', emitterCard: false, [
          _row(
            'Plays',
            Text(
              length.isFinite
                  ? '${_seconds(length)}, then it is done'
                  : 'Until stopped: an emitter loops',
              style: _label,
            ),
          ),
          _row(
            'Seen to',
            tooltip:
                'Metres from the camera beyond which it is neither run '
                'nor drawn; 0 always',
            Row(
              children: [
                Expanded(
                  child: MiniNumberField(
                    key: ValueKey('cull:${f.cullDistance}'),
                    value: f.cullDistance,
                    fractionDigits: 0,
                    onSubmitted: (v) {
                      if (!v.isFinite) return;
                      edit(
                        effect.copyWith(cullDistance: math.max(0, v)),
                        label: 'Seen to',
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text('m', style: _label),
                ),
              ],
            ),
          ),
          _row(
            'Emitters',
            Text(
              '${f.emitters.length} '
              '(${f.emitters.where((e) => e.enabled).length} on)',
              style: _label,
            ),
          ),
        ]),
        _card('light', emitterCard: false, [
          _row(
            'Light',
            Row(
              children: [
                EditorToggle(
                  key: const ValueKey('light:on'),
                  value: light != null,
                  label: 'Gives off light',
                  onChanged: (on) => edit(
                    on
                        ? effect.copyWith(light: const ParticleLightSpec())
                        : effect.copyWith(clearLight: true),
                    label: on ? 'Add light' : 'Remove light',
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(child: Text('Gives off light', style: _label)),
              ],
            ),
          ),
          if (light != null) ...[
            _row(
              'Colour',
              Align(
                alignment: Alignment.centerLeft,
                child: MiniColorField(
                  key: ValueKey('light:colour:${light.color}'),
                  color: Color(light.color),
                  title: 'Light',
                  onPreview: (c) =>
                      previewLight((l) => l.copyWith(color: c.toARGB32())),
                  onPreviewEnd: endPreview,
                  onChanged: (c) => setLight(
                    (l) => l.copyWith(color: c.toARGB32()),
                    'Light colour',
                  ),
                ),
              ),
            ),
            _row(
              'Intensity',
              EditorSlider(
                value: light.intensity.clamp(0, 100).toDouble(),
                min: 0,
                max: 100,
                step: 0.5,
                decimals: 1,
                onChanged: (v) => previewLight((l) => l.copyWith(intensity: v)),
                onChangeEnd: (v) =>
                    setLight((l) => l.copyWith(intensity: v), 'Intensity'),
              ),
            ),
            _row(
              'Reach',
              MiniNumberField(
                key: ValueKey('light:range:${light.range}'),
                value: light.range,
                fractionDigits: 2,
                onSubmitted: (v) =>
                    setLight((l) => l.copyWith(range: math.max(0, v)), 'Reach'),
              ),
              tooltip: 'How far it reaches, metres',
            ),
            _row(
              'Lasts',
              MiniNumberField(
                key: ValueKey('light:duration:${light.duration}'),
                value: light.duration,
                fractionDigits: 3,
                onSubmitted: (v) => setLight(
                  (l) => l.copyWith(duration: math.max(0, v)),
                  'Lasts',
                ),
              ),
              tooltip: 'How long it shines, seconds',
            ),
            _wide(
              'Over its time',
              ParticleCurveEditor(
                key: const ValueKey('light:curve'),
                curve: light.curve,
                onPreview: (c) => previewLight((l) => l.copyWith(curve: c)),
                onPreviewEnd: endPreview,
                onChanged: (c) =>
                    setLight((l) => l.copyWith(curve: c), 'Light curve'),
              ),
            ),
            _row(
              'Offset',
              ParticleVectorField(
                value: light.offset,
                onChanged: (v) =>
                    setLight((l) => l.copyWith(offset: v), 'Light offset'),
              ),
            ),
            _hint('Turn the preview\'s floor on to see what it lights.'),
          ],
        ]),
        const SizedBox(height: 16),
      ],
    );
  }
}

String _title(String camel) {
  final spaced = camel.replaceAllMapped(
    RegExp('[A-Z]'),
    (m) => ' ${m[0]!.toLowerCase()}',
  );
  return spaced[0].toUpperCase() + spaced.substring(1);
}
