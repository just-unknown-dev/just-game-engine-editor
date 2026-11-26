part of 'particle_workspace.dart';

/// The particle window's emitters: the effect's own settings, its emitters
/// in order (to pick, switch on and off, rename, drag into another order,
/// duplicate and take away), and what is wrong with it.
extension ParticleWorkspaceEmitters on ParticleEffectWorkspaceState {
  /// What is wrong with the effect as it is [drawn]: [validate]'s
  /// problems, then the editor's own hints, each with the emitter it is
  /// about (-1: the effect).
  List<(int, String)> problems() {
    final f = drawn;
    int owner(String problem) {
      for (var i = 0; i < f.emitters.length; i++) {
        final name = f.emitters[i].name;
        if (problem.startsWith('"$name"') ||
            problem.endsWith('called "$name".')) {
          return i;
        }
      }
      return -1;
    }

    return [
      for (final p in f.validate()) (owner(p), p),
      ...ParticleEffectEdits.hints(f),
    ];
  }

  Widget _heading(String text, {List<Widget> actions = const []}) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 6, 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text.toUpperCase(),
            style: TextStyle(
              color: EditorTheme.textMuted,
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
        ),
        ...actions,
      ],
    ),
  );

  Widget _stack() {
    final f = drawn;
    final wrong = problems();
    final warned = {for (final (i, _) in wrong) i};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (offersPresets) _presetStrip(),
        _heading(
          'Emitters',
          actions: [
            Builder(
              builder: (context) => EditorIconButton(
                key: const ValueKey('particles.add'),
                icon: Icons.add,
                tooltip: 'Add an emitter: a blank one, or one of a preset',
                iconSize: 16,
                size: 24,
                onTap: () => _addMenu(context),
              ),
            ),
          ],
        ),
        _effectRow(warned.contains(-1)),
        const SizedBox(height: 2),
        Expanded(
          child: ReorderableListView.builder(
            buildDefaultDragHandles: false,
            itemCount: f.emitters.length,
            onReorderItem: moveEmitter,
            proxyDecorator: (child, _, _) =>
                Material(color: Colors.transparent, child: child),
            itemBuilder: (context, i) => _emitterRow(
              i,
              f.emitters[i],
              warn: warned.contains(i),
              key: ValueKey('emitter:$i'),
            ),
          ),
        ),
        if (wrong.isNotEmpty) _problems(wrong),
      ],
    );
  }

  Widget _presetStrip() => Container(
    margin: const EdgeInsets.fromLTRB(8, 8, 8, 2),
    padding: const EdgeInsets.fromLTRB(10, 6, 4, 8),
    decoration: BoxDecoration(
      color: EditorTheme.accent.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: EditorTheme.accent.withValues(alpha: 0.35)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Start from a preset',
                style: TextStyle(color: EditorTheme.textPrimary, fontSize: 11),
              ),
            ),
            EditorIconButton(
              icon: Icons.close,
              tooltip: 'Keep this one',
              iconSize: 12,
              size: 20,
              onTap: () => _update(() => _fresh = false),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final p in ParticlePreset.all)
              EditorChip(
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

  Future<void> _addMenu(BuildContext anchor) async {
    final templates = ParticlePreset.emitterTemplates;
    String about(ParticleEmitterSpec e) {
      final how = e.triggeredOnly
          ? 'fired by another'
          : e.bursts.isNotEmpty && e.rate.max == 0
          ? 'a burst'
          : e.loop
          ? 'keeps going'
          : 'over ${e.duration} s';
      return '${e.render.texture.isEmpty ? e.render.sprite : 'an image'}, '
          '$how';
    }

    final picked = await showPickMenu<int>(
      anchor,
      hint: 'Search emitters',
      groups: [
        const PickMenuGroup('New', [
          PickMenuItem(-1, 'Blank emitter', detail: 'Soft dots in a cone'),
        ]),
        for (final p in ParticlePreset.all)
          PickMenuGroup(p.label, [
            for (var i = 0; i < templates.length; i++)
              if (templates[i].$1 == p.label)
                PickMenuItem(
                  i,
                  templates[i].$2.name,
                  detail: about(templates[i].$2),
                ),
          ]),
      ],
    );
    if (picked == null || !mounted) return;
    addEmitter(
      picked < 0 ? ParticlePreset.starter.emitters.first : templates[picked].$2,
    );
  }

  Widget _effectRow(bool warn) {
    final f = drawn;
    final picked = _selected < 0;
    final length = f.length;
    final parts = [
      length.isFinite ? 'plays ${_seconds(length)}' : 'keeps going',
      if (f.light != null) 'light',
      f.cullDistance > 0 ? 'to ${_trim(f.cullDistance)} m' : 'never culled',
    ];
    return _rowShell(
      key: const ValueKey('emitter:effect'),
      picked: picked,
      onTap: () => select(-1),
      child: Row(
        children: [
          const SizedBox(width: 6),
          Icon(Icons.auto_awesome, size: 14, color: EditorTheme.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Effect',
                  style: TextStyle(
                    color: EditorTheme.textPrimary,
                    fontSize: 12,
                  ),
                ),
                Text(
                  parts.join(' · '),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: EditorTheme.textMuted, fontSize: 10),
                ),
              ],
            ),
          ),
          if (warn) _warnIcon(),
        ],
      ),
    );
  }

  Widget _warnIcon() => Padding(
    padding: const EdgeInsets.only(left: 2, right: 4),
    child: Icon(
      Icons.warning_amber_rounded,
      size: 13,
      color: EditorTheme.warning,
    ),
  );

  Widget _rowShell({
    required Key key,
    required bool picked,
    required VoidCallback onTap,
    VoidCallback? onDoubleTap,
    required Widget child,
  }) => Padding(
    key: key,
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    child: Material(
      color: picked ? EditorTheme.selectionBg : Colors.transparent,
      borderRadius: BorderRadius.circular(4),
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        hoverColor: EditorTheme.hoverBg,
        onTap: onTap,
        onDoubleTap: onDoubleTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: child,
        ),
      ),
    ),
  );

  Widget _emitterRow(
    int i,
    ParticleEmitterSpec e, {
    required bool warn,
    required Key key,
  }) {
    final picked = i == _selected;
    final muted = !e.enabled;
    final how = e.triggeredOnly
        ? 'fired by another'
        : [
            if (e.rate.max > 0) '${_trim(e.rate.max)}/s',
            if (e.bursts.isNotEmpty)
              e.bursts.length == 1
                  ? 'a burst of ${_rangeText(e.bursts.first.count)}'
                  : '${e.bursts.length} bursts',
            if (e.rateOverDistance > 0) '${_trim(e.rateOverDistance)}/m',
          ].join(', ');
    return _rowShell(
      key: key,
      picked: picked,
      onTap: () => select(i),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: i,
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Icon(
                  Icons.drag_indicator,
                  size: 14,
                  color: EditorTheme.textMuted,
                ),
              ),
            ),
          ),
          SizedBox(
            width: 30,
            child: FittedBox(
              child: EditorToggle(
                key: ValueKey('emitter:$i:enabled'),
                value: e.enabled,
                label: e.enabled ? 'Plays: switch it off' : 'Off: switch it on',
                onChanged: (on) => setEmitterEnabled(i, on),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _renaming == i
                ? SizedBox(
                    height: 26,
                    // Left — kept or not — the name shows again.
                    child: Focus(
                      skipTraversal: true,
                      onFocusChange: (has) {
                        if (!has && mounted) _update(() => _renaming = null);
                      },
                      child: CommitTextField(
                        key: ValueKey('emitter:$i:rename'),
                        value: e.name,
                        autofocus: true,
                        accept: (t) => t.trim().isNotEmpty,
                        onCommit: (t) {
                          _update(() => _renaming = null);
                          renameEmitter(i, t);
                        },
                        style: TextStyle(
                          color: EditorTheme.textPrimary,
                          fontSize: 12,
                        ),
                        decoration: InspectorField.decoration(),
                      ),
                    ),
                  )
                // Double-click the name to type a new one: only there, so a
                // click on the row's switch or menu isn't held up.
                : GestureDetector(
                    key: ValueKey('emitter:$i:name'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => select(i),
                    onDoubleTap: () => _update(() {
                      _selected = i;
                      _renaming = i;
                    }),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.name,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: muted
                                ? EditorTheme.textMuted
                                : EditorTheme.textPrimary,
                            fontSize: 12,
                            decoration: muted
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        Text(
                          how.isEmpty ? 'lets nothing out' : how,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: EditorTheme.textMuted,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          if (e.minQuality != ParticleQualityLevel.low)
            Tooltip(
              message: 'Shown at ${e.minQuality.name} quality and above',
              child: Container(
                margin: const EdgeInsets.only(left: 2),
                padding: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(color: EditorTheme.border),
                ),
                child: Text(
                  e.minQuality == ParticleQualityLevel.medium ? 'M+' : 'H',
                  style: TextStyle(color: EditorTheme.textMuted, fontSize: 9),
                ),
              ),
            ),
          if (warn) _warnIcon(),
          Builder(
            builder: (context) => EditorIconButton(
              key: ValueKey('emitter:$i:more'),
              icon: Icons.more_vert,
              tooltip: 'Rename, duplicate, move or take it away',
              iconSize: 14,
              size: 22,
              onTap: () => _emitterMenu(context, i),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _emitterMenu(BuildContext anchor, int i) async {
    final n = effect.emitters.length;
    final picked = await showEditorMenuBelow<String>(anchor, [
      editorMenuItem('rename', 'Rename', icon: Icons.edit_outlined),
      editorMenuItem(
        'duplicate',
        'Duplicate',
        icon: Icons.copy_outlined,
        shortcut: EditorKeys.withPrimary('D'),
      ),
      editorMenuItem('up', 'Move up', icon: Icons.arrow_upward, enabled: i > 0),
      editorMenuItem(
        'down',
        'Move down',
        icon: Icons.arrow_downward,
        enabled: i < n - 1,
      ),
      editorMenuDivider(),
      editorMenuItem(
        'remove',
        'Take away',
        icon: Icons.delete_outline,
        color: EditorTheme.error,
        shortcut: 'Delete',
      ),
    ]);
    if (!mounted) return;
    switch (picked) {
      case 'rename':
        _update(() {
          _selected = i;
          _renaming = i;
        });
      case 'duplicate':
        duplicateEmitter(i);
      case 'up':
        moveEmitter(i, i - 1);
      case 'down':
        moveEmitter(i, i + 1);
      case 'remove':
        removeEmitter(i);
    }
  }

  Widget _problems(List<(int, String)> wrong) => ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: 180),
    child: Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: EditorTheme.border)),
      ),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 6),
        children: [
          _heading('Problems (${wrong.length})'),
          for (final (i, text) in wrong)
            InkWell(
              onTap: () => select(i),
              hoverColor: EditorTheme.hoverBg,
              child: Padding(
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
            ),
        ],
      ),
    ),
  );
}

String _trim(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  final s = v.toStringAsFixed(3);
  return s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

String _rangeText(ParticleRange r) =>
    r.isConstant ? _trim(r.min) : '${_trim(r.min)}–${_trim(r.max)}';

String _seconds(double s) => '${_trim((s * 100).roundToDouble() / 100)} s';
