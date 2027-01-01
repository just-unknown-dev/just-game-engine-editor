import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine.dart'
    show SceneMode, TransformComponent;
import 'transform_toolbar.dart';

/// What a right-click on the Gizmos button slides out, for the editor's
/// mode now ([mode]): its gizmos shown or hidden, each kind on or off, and
/// the ways back — every kind, the mode as it starts — or the same in
/// every mode. The other modes keep their own.
///
/// Under Icons is each kind of icon the scene has, and below, how icons and
/// colliders are drawn: the same in every mode.
class GizmoMenu extends StatefulWidget {
  const GizmoMenu({
    super.key,
    required this.scope,
    required this.settings,
    required this.mode,
    required this.onClose,
    this.room = double.infinity,
  });

  final EditorScope scope;
  final OverlayUiSettings settings;

  /// The mode whose gizmos it sets.
  final GizmoMode mode;

  /// Puts it away: Esc, or the bar's click elsewhere.
  final VoidCallback onClose;

  /// How tall it may stand: its rows scroll past that.
  final double room;

  /// How wide it stands.
  static const double width = 280;

  @override
  State<GizmoMenu> createState() => _GizmoMenuState();
}

class _GizmoMenuState extends State<GizmoMenu> {
  final FocusNode _focus = FocusNode(debugLabel: 'gizmoMenu');

  @override
  void initState() {
    super.initState();
    // Keys to it at once: Esc puts it away, Tab walks the switches.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  GizmoModeSettings get _mine => widget.settings.gizmos.of(widget.mode);

  /// The mode's gizmos as [settings]; the other modes as they are.
  void _set(GizmoModeSettings settings) => widget.scope.prefs.change(
    (s) => s.copyWith(gizmos: s.gizmos.withMode(widget.mode, settings)),
  );

  /// Every mode's gizmos as this mode's.
  void _everyMode() {
    final mine = _mine;
    widget.scope.prefs.change(
      (s) => s.copyWith(
        gizmos: GizmoSettings(editor: mine, designer: mine, play: mine),
      ),
    );
  }

  void _change(OverlayUiSettings Function(OverlayUiSettings s) change) =>
      widget.scope.prefs.change(change);

  /// The kinds of icon there is one of in the scene, and any turned off, so
  /// that it can be turned on again: one of each id.
  List<EditorMarker> _iconKinds() {
    final hidden = widget.settings.hiddenIcons;
    final world = widget.scope.world;
    final seen = <String>{};
    return [
      for (final marker in widget.scope.markers)
        if (hidden.contains(marker.id) ||
            world
                .query([TransformComponent, ...marker.components])
                .any((e) => marker.where?.call(e) ?? true))
          if (seen.add(marker.id)) marker,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final mine = _mine;
    final mode = widget.mode;
    final gizmos = widget.settings.gizmos;
    final asItStarts = GizmoModeSettings.defaultFor(mode);
    final sameEverywhere = GizmoMode.values.every((m) => gizmos.of(m) == mine);
    // Esc is the menu's: the editor's handler sees the key first, and its
    // Esc would also clear the selection.
    return EditorKeyClaim(
      claims: _isEscape,
      child: Focus(
        focusNode: _focus,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape) {
            widget.onClose();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: _menu(mine, mode, asItStarts, sameEverywhere),
      ),
    );
  }

  List<Widget> _rows(GizmoModeSettings mine, GizmoMode mode) {
    final settings = widget.settings;
    final space = widget.scope.sceneState.editingMode == SceneMode.threeD;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
        child: Row(
          children: [
            Text(
              'Gizmos',
              style: TextStyle(
                color: EditorTheme.textBright,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                '· ${mode.label}',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: EditorTheme.textMuted, fontSize: 10.5),
              ),
            ),
          ],
        ),
      ),
      _GizmoRow(
        label: 'Show gizmos',
        tooltip:
            'Everything below, in ${mode.label} only; the other '
            'modes keep their own. The button switches this too.',
        value: mine.shown,
        strong: true,
        onChanged: (v) => _set(mine.copyWith(shown: v)),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 3),
        child: EditorDivider(),
      ),
      for (final kind in GizmoKind.values) ...[
        _GizmoRow(
          label: kind.label,
          tooltip: kind.description,
          value: !mine.hidden.contains(kind),
          // Still set while hidden: ready for when they are shown.
          dim: !mine.shown,
          onChanged: (v) => _set(mine.withKind(kind, on: v)),
        ),
        if (kind == GizmoKind.icons)
          for (final marker in _iconKinds())
            _GizmoRow(
              label: marker.name,
              tooltip: 'The icons of this kind, in every mode',
              icon: marker.icon,
              iconColor: marker.color,
              value: !settings.hiddenIcons.contains(marker.id),
              dim: !mine.shows(GizmoKind.icons),
              onChanged: (v) => _change(
                (s) => s.copyWith(
                  hiddenIcons: {
                    for (final id in s.hiddenIcons)
                      if (id != marker.id) id,
                    if (!v) marker.id,
                  },
                ),
              ),
            ),
      ],
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 3),
        child: EditorDivider(),
      ),
      _GizmoLine(
        label: 'Icon size',
        tooltip: 'How big the icons are drawn, in every mode',
        child: EditorSlider(
          value: settings.iconScale,
          min: OverlayUiSettings.iconScaleRange.min,
          max: OverlayUiSettings.iconScaleRange.max,
          step: 0.05,
          displayScale: 100,
          unit: '%',
          accent: settings.accent,
          // Seen as it is dragged, kept where it ends.
          onChanged: (v) {
            final live = widget.scope.prefs.settings;
            live.value = live.value.copyWith(iconScale: v);
          },
          onChangeEnd: (v) => _change((s) => s.copyWith(iconScale: v)),
        ),
      ),
      if (space) ...[
        _GizmoLine(
          label: 'Behind',
          tooltip:
              'What an icon does behind something: drawn all the same, '
              'faint, or not at all',
          child: EditorSegmented<IconsBehind>(
            value: settings.iconsBehind,
            options: [for (final b in IconsBehind.values) (b, b.label)],
            tooltips: {for (final b in IconsBehind.values) b: b.description},
            accent: settings.accent,
            expand: true,
            onChanged: (b) => _change((s) => s.copyWith(iconsBehind: b)),
          ),
        ),
        _GizmoRow(
          label: 'Every collider',
          tooltip:
              'Outline every collider in view, or only those of what is '
              'selected. The Collision view always shows them all.',
          value: settings.allColliders3D,
          dim: !mine.shows(GizmoKind.colliders),
          onChanged: (v) => _change((s) => s.copyWith(allColliders3D: v)),
        ),
      ],
    ];
  }

  static bool _isEscape(KeyEvent event) =>
      event.logicalKey == LogicalKeyboardKey.escape;

  Widget _menu(
    GizmoModeSettings mine,
    GizmoMode mode,
    GizmoModeSettings asItStarts,
    bool sameEverywhere,
  ) {
    return FloatingToolFrame(
      settings: widget.settings,
      horizontalPadding: EditorMetrics.space(4),
      child: ConstrainedBox(
        constraints: BoxConstraints.tightFor(width: GizmoMenu.width).copyWith(
          // The frame's own padding and line.
          maxHeight: widget.room - FloatingToolFrame.heightFor(0),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _rows(mine, mode),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 3),
              child: EditorDivider(),
            ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 2,
              children: [
                Tooltip(
                  message: 'Every kind on',
                  child: EditorButton(
                    label: 'All kinds',
                    kind: EditorButtonKind.ghost,
                    onPressed:
                        mine.hidden.isEmpty &&
                            widget.settings.hiddenIcons.isEmpty
                        ? null
                        : () {
                            _set(mine.copyWith(hidden: const {}));
                            _change((s) => s.copyWith(hiddenIcons: const {}));
                          },
                  ),
                ),
                Tooltip(
                  message:
                      '${mode.label} as it starts: gizmos '
                      '${asItStarts.shown ? 'shown' : 'hidden'}, every '
                      'kind on',
                  child: EditorButton(
                    label: 'Reset',
                    kind: EditorButtonKind.ghost,
                    onPressed: mine == asItStarts
                        ? null
                        : () => _set(asItStarts),
                  ),
                ),
                Tooltip(
                  message:
                      'The editor, the Level Designer and a play-test '
                      'all as this',
                  child: EditorButton(
                    label: 'Every mode',
                    kind: EditorButtonKind.ghost,
                    onPressed: sameEverywhere ? null : _everyMode,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One line of the menu: what it switches, and the switch. A click
/// anywhere on the line switches it.
class _GizmoRow extends StatelessWidget {
  const _GizmoRow({
    required this.label,
    required this.tooltip,
    required this.value,
    required this.onChanged,
    this.strong = false,
    this.dim = false,
    this.icon,
    this.iconColor,
  });

  final String label;
  final String tooltip;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// The mode's own switch, over the kinds.
  final bool strong;

  /// A kind while the mode's gizmos are hidden.
  final bool dim;

  /// A kind of icon's own, before its name and set in from the rest.
  final IconData? icon;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    waitDuration: const Duration(milliseconds: 600),
    child: InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(EditorMetrics.radiusSm),
      child: Padding(
        padding: EdgeInsets.only(left: icon == null ? 8 : 18, right: 2),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 13,
                color: iconColor?.withValues(alpha: dim || !value ? 0.4 : 1),
              ),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: dim
                      ? EditorTheme.textMuted
                      : strong
                      ? EditorTheme.textBright
                      : EditorTheme.textSecondary,
                  fontSize: 11,
                  fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            EditorToggle(value: value, label: label, onChanged: onChanged),
          ],
        ),
      ),
    ),
  );
}

/// One line of the menu with something other than a switch: its name and
/// the control.
class _GizmoLine extends StatelessWidget {
  const _GizmoLine({
    required this.label,
    required this.tooltip,
    required this.child,
  });

  final String label;
  final String tooltip;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 2, 4, 2),
    child: Row(
      children: [
        Tooltip(
          message: tooltip,
          waitDuration: const Duration(milliseconds: 600),
          child: SizedBox(
            width: 50,
            child: Text(
              label,
              style: TextStyle(color: EditorTheme.textSecondary, fontSize: 11),
            ),
          ),
        ),
        Expanded(child: child),
      ],
    ),
  );
}
