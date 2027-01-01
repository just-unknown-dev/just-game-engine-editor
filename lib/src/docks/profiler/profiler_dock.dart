import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_debugger/just_debugger.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine.dart';

import '../dock_widgets.dart';
import 'compare_page.dart';
import 'flame_view.dart';
import 'frame_capture.dart';
import 'gpu_page.dart';
import 'memory_page.dart';
import 'profiler_look.dart';
import 'profiler_session.dart';

/// The Profiler's pages.
enum ProfilerPage {
  systems('Systems', Icons.view_list_rounded, 'What each system costs'),
  flame('Flame', Icons.local_fire_department_rounded, 'One frame, in time'),
  memory('Memory', Icons.memory_rounded, 'What is held, thing by thing'),
  gpu('GPU', Icons.tune_rounded, 'What each part of the picture costs'),
  compare('Compare', Icons.compare_arrows_rounded, 'With a recording'),
  details('Details', Icons.insights_rounded, "The engine's own counters");

  const ProfilerPage(this.label, this.icon, this.tooltip);

  final String label;
  final IconData icon;
  final String tooltip;
}

/// The Profiler: the frames of this editor's game, or of one running on a
/// device, and what they cost, down to a piece of one frame.
class ProfilerDock extends StatefulWidget {
  const ProfilerDock({
    super.key,
    required this.scope,
    required this.dock,
    required this.session,
    this.details,
  });

  final EditorScope scope;
  final DockContext dock;

  /// The editor's, so what was captured outlives a tab switch.
  final ProfilerSession session;

  /// The runtime and history pages, shown under "Details".
  final WidgetBuilder? details;

  @override
  State<ProfilerDock> createState() => _ProfilerDockState();
}

class _ProfilerDockState extends State<ProfilerDock> {
  ProfilerSession get _session => widget.session;
  FrameCapture get _capture => _session.capture;
  ProfilerPage _page = ProfilerPage.systems;

  /// A new frame arrives every frame: the dock is drawn again a few times
  /// a second for them, not sixty.
  Timer? _redraw;

  @override
  void initState() {
    super.initState();
    _capture.addListener(_changed);
    _session.addListener(_now);
    // One picked here stays; otherwise the settings' target rate.
    _capture.budgetMs =
        widget.dock.memory?.read<double>('budgetMs') ??
        widget.scope.prefs.settings.value.frameBudgetMs;
    final page = widget.dock.memory?.read<String>('page');
    _page = ProfilerPage.values.asNameMap()[page] ?? ProfilerPage.systems;
  }

  @override
  void dispose() {
    _capture.removeListener(_changed);
    _session.removeListener(_now);
    _redraw?.cancel();
    super.dispose();
  }

  void _now() {
    if (mounted) setState(() {});
  }

  void _changed() {
    if (!mounted) return;
    // Paused, a click looks at a frame: that shows at once.
    if (_capture.paused) {
      _redraw?.cancel();
      _redraw = null;
      setState(() {});
      return;
    }
    _redraw ??= Timer(const Duration(milliseconds: 100), () {
      _redraw = null;
      if (mounted) setState(() {});
    });
  }

  void _setBudget(double ms) {
    setState(() => _capture.budgetMs = ms);
    widget.dock.memory?.write('budgetMs', ms);
  }

  void _open(ProfilerPage page) {
    setState(() => _page = page);
    widget.dock.memory?.write('page', page.name);
    if (page == ProfilerPage.memory && _session.memory == null) {
      unawaited(_session.readMemory());
    }
  }

  void _log(String text, {bool failed = false}) => widget.scope.log.log(
    text,
    source: 'profiler',
    level: failed ? DebuggerLogLevel.error : DebuggerLogLevel.info,
  );

  Future<void> _save() async {
    // Held still, so what is saved is what was looked at.
    _capture.paused = true;
    final scene = widget.scope.sceneState.activeScene.value?.name;
    final now = TimeOfDay.now();
    String two(int n) => '$n'.padLeft(2, '0');
    final name = await showEditorPrompt(
      context,
      title: 'Save the recording',
      initial: '${scene ?? 'game'} ${two(now.hour)}.${two(now.minute)}',
      hint: 'Before the new lamps',
      actionLabel: 'Save',
      validate: _session.problemWithName,
    );
    if (name == null) return;
    try {
      await _session.save(
        name,
        about: {if (!_session.link.isElsewhere) 'Level': ?scene},
      );
      _log('Saved ${_capture.samples.length} frames as "$name"');
    } on Object catch (error) {
      _log('Could not save the recording: $error', failed: true);
    }
  }

  Future<void> _openRecording(BuildContext button) async {
    final saved = await _session.saved();
    if (!button.mounted) return;
    final picked = await showEditorMenuBelow<SavedRecording>(button, [
      editorMenuHeading('Recordings'),
      if (saved.isEmpty)
        const PopupMenuItem(
          enabled: false,
          height: 30,
          child: EditorLook(
            child: Text('None saved yet', style: TextStyle(fontSize: 11)),
          ),
        ),
      for (final one in saved.take(20)) editorMenuItem(one, one.name),
    ]);
    if (picked == null) return;
    final recording = await _session.read(picked);
    if (recording != null) _capture.show(recording);
  }

  Future<void> _pickGame(BuildContext button) async {
    final running = _session.runningGame;
    final elsewhere = _session.link.isElsewhere;
    final picked = await showEditorMenuBelow<_Game>(button, [
      editorMenuItem(
        _Game.here,
        'The game in this editor',
        icon: elsewhere ? null : Icons.check_rounded,
        iconSlot: true,
      ),
      if (running != null)
        editorMenuItem(
          _Game.running,
          'The one `just game run` started',
          iconSlot: true,
        ),
      editorMenuItem(_Game.address, 'One at an address…', iconSlot: true),
    ]);
    if (picked == null || !mounted) return;
    switch (picked) {
      case _Game.here:
        await _session.disconnect();
      case _Game.running:
        await _session.connect(running!);
      case _Game.address:
        final address = await showEditorPrompt(
          context,
          title: 'Profile a running game',
          hint: 'http://127.0.0.1:50300/…',
          actionLabel: 'Connect',
        );
        if (address != null) await _session.connect(address);
    }
  }

  @override
  Widget build(BuildContext context) {
    final problem = _session.problem;
    final recording = _capture.recording;
    return Column(
      children: [
        _toolbar(),
        if (problem != null) _Notice(problem, color: EditorTheme.warning),
        if (recording != null && _page != ProfilerPage.memory)
          _Notice(
            'Looking at the recording "$recording".',
            color: EditorTheme.info,
            action: 'Back to the game',
            onAction: () => _capture.paused = false,
          ),
        Expanded(
          child: switch (_page) {
            ProfilerPage.systems || ProfilerPage.flame => _frames(),
            ProfilerPage.memory => MemoryPage(session: _session),
            ProfilerPage.gpu => GpuPage(session: _session),
            ProfilerPage.compare => ComparePage(session: _session),
            ProfilerPage.details =>
              widget.details?.call(context) ?? const SizedBox.shrink(),
          },
        ),
      ],
    );
  }

  Widget _toolbar() {
    final samples = _capture.samples;
    return EditorToolbar(
      children: [
        EditorIconButton(
          icon: _capture.paused
              ? Icons.play_arrow_rounded
              : Icons.pause_rounded,
          tooltip: _capture.paused
              ? 'Resume capturing'
              : 'Pause, to look at a frame',
          isActive: _capture.paused,
          color: EditorTheme.warning,
          onTap: () => _capture.paused = !_capture.paused,
        ),
        EditorIconButton(
          icon: Icons.delete_outline_rounded,
          tooltip: 'Clear the capture',
          onTap: samples.isEmpty ? null : _session.clear,
        ),
        const SizedBox(width: 2),
        Builder(
          builder: (button) => EditorChip(
            label: _session.isConnecting ? 'Connecting…' : _session.link.name,
            icon: _session.link.isElsewhere
                ? Icons.phonelink_rounded
                : Icons.desktop_windows_rounded,
            tooltip:
                "Whose frames: this editor's game, or one running "
                'elsewhere',
            selected: _session.link.isElsewhere,
            onTap: () => unawaited(_pickGame(button)),
          ),
        ),
        const SizedBox(width: 12),
        for (final page in ProfilerPage.values)
          if (page != ProfilerPage.details || widget.details != null)
            EditorChip(
              label: page.label,
              icon: page.icon,
              tooltip: page.tooltip,
              selected: _page == page,
              onTap: () => _open(page),
            ),
        const Spacer(),
        const SizedBox(width: 8),
        Builder(
          builder: (button) => EditorIconButton(
            icon: Icons.folder_open_rounded,
            tooltip: 'Open a saved recording',
            onTap: () => unawaited(_openRecording(button)),
          ),
        ),
        EditorIconButton(
          icon: Icons.save_alt_rounded,
          tooltip: 'Save the recording',
          onTap: samples.isEmpty || _capture.recording != null ? null : _save,
        ),
      ],
    );
  }

  Widget _frames() {
    final samples = _capture.samples;
    final selected = _capture.selected;
    if (selected == null) {
      return EditorEmptyState(
        icon: Icons.speed_rounded,
        title: 'No frames yet',
        hint: _session.link.isElsewhere
            ? 'Frames come while the game there runs and is not paused.'
            : 'Frames are captured while the game runs. Press Play, then '
                  'pause here and click a frame to see what it cost.',
      );
    }
    return Column(
      children: [
        _measures(),
        SizedBox(
          height: 80,
          child: LayoutBuilder(
            builder: (context, box) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _pick(d.localPosition.dx, box.maxWidth),
              onHorizontalDragUpdate: (d) =>
                  _pick(d.localPosition.dx, box.maxWidth),
              child: CustomPaint(
                key: const ValueKey('frame-graph'),
                size: Size(box.maxWidth, 80),
                painter: _FrameGraphPainter(
                  values: [for (final s in samples) _capture.valueOf(s)],
                  last: samples.last.number,
                  budgetMs: _capture.budgetMs,
                  selected: _capture.selectedIndex,
                ),
              ),
            ),
          ),
        ),
        _breakdown(selected),
        Expanded(
          child: _page == ProfilerPage.flame
              ? FlameView(frame: selected, capture: _capture)
              : _table(),
        ),
      ],
    );
  }

  /// What the graph shows, what it is held to, and its figures.
  Widget _measures() {
    final piece = _capture.piece;
    final stat = _capture.stat;
    final spikes = _capture.spikes;
    String ms(double? value) => value == null ? '–' : milliseconds(value);
    return EditorToolbar(
      children: [
        for (final measure in FrameMeasure.values)
          EditorChip(
            label: measure.label,
            tooltip: measure.tooltip,
            selected: piece == null && _capture.measure == measure,
            onTap: () => _capture.measure = measure,
          ),
        if (piece != null)
          EditorChip(
            label: piece,
            icon: Icons.close_rounded,
            color: pieceColor(piece),
            tooltip: 'Only this piece; press for all of it again',
            selected: true,
            onTap: () => _capture.piece = null,
          ),
        const SizedBox(width: 12),
        Text(
          'Budget',
          style: TextStyle(color: EditorTheme.textMuted, fontSize: 10),
        ),
        for (final fps in {
          widget.scope.prefs.settings.value.targetFps.round(),
          60,
          30,
        }.toList()..sort((a, b) => b.compareTo(a)))
          EditorChip(
            label: '$fps fps',
            selected: (_capture.budgetMs - 1000 / fps).abs() < 0.01,
            onTap: () => _setBudget(1000 / fps),
          ),
        const Spacer(),
        const SizedBox(width: 12),
        ProfilerFigure('avg', ms(stat?.average)),
        ProfilerFigure('95%', ms(stat?.p95)),
        ProfilerFigure('worst', ms(stat?.worst)),
        ProfilerFigure(
          'over budget',
          '$spikes',
          color: spikes > 0 ? EditorTheme.error : null,
        ),
        ProfilerFigure('frames', '${_capture.samples.length}'),
      ],
    );
  }

  Widget _table() => DockTable<PieceStat>(
    rows: _capture.pieceStats,
    isSelected: (s) => s.name == _capture.piece,
    onTap: (s) => _capture.piece = s.name == _capture.piece ? null : s.name,
    columns: [
      DockColumn(
        label: 'System',
        flex: 3,
        text: (s) => s.name,
        color: (s) => pieceColor(s.name),
      ),
      DockColumn(
        label: _capture.selectedIndex == null ? 'Last ms' : 'Frame ms',
        numeric: true,
        text: (s) => s.selected.toStringAsFixed(3),
        sortKey: (s) => s.selected,
      ),
      DockColumn(
        label: 'Avg ms',
        numeric: true,
        text: (s) => s.average.toStringAsFixed(3),
        sortKey: (s) => s.average,
      ),
      DockColumn(
        label: 'Max ms',
        numeric: true,
        text: (s) => s.max.toStringAsFixed(3),
        sortKey: (s) => s.max,
        color: (s) =>
            s.max > _capture.budgetMs / 2 ? EditorTheme.warning : null,
      ),
      DockColumn(
        label: 'Share',
        numeric: true,
        text: (s) => '${(s.share * 100).toStringAsFixed(1)}%',
        sortKey: (s) => s.share,
      ),
    ],
  );

  void _pick(double x, double width) {
    final n = _capture.samples.length;
    if (n == 0 || width <= 0) return;
    final slot = width / math.max(n, _FrameGraphPainter.minSlots);
    // Bars are right-aligned: the newest frame is at the right edge.
    final fromRight = ((width - x) / slot).floor();
    _capture.select(n - 1 - fromRight);
  }

  /// The selected frame as one bar, a segment per piece.
  Widget _breakdown(ProfileFrame frame) {
    final parts = frame.parts.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = parts.fold(0.0, (a, e) => a + e.value);
    final said = [
      'Frame ${frame.number}',
      milliseconds(frame.workMs),
      if (frame.uiMs case final ui?) 'UI ${milliseconds(ui)}',
      if (frame.rasterMs case final raster?) 'raster ${milliseconds(raster)}',
      for (final MapEntry(:key, :value) in frame.counters.entries.take(3))
        '$value ${key.toLowerCase()}',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 3, 8, 5),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              said,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: frame.workMs > _capture.budgetMs
                    ? EditorTheme.error
                    : EditorTheme.textSecondary,
                fontSize: 10,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 12,
                child: total <= 0
                    ? ColoredBox(color: EditorTheme.surfaceDarker)
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final e in parts)
                            Expanded(
                              flex: math.max(
                                1,
                                (e.value / total * 1000).round(),
                              ),
                              child: Tooltip(
                                message: '${e.key}: ${milliseconds(e.value)}',
                                child: ColoredBox(color: pieceColor(e.key)),
                              ),
                            ),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Which game to look at.
enum _Game { here, running, address }

/// A line over the page: what went wrong, or what is shown.
class _Notice extends StatelessWidget {
  const _Notice(this.text, {required this.color, this.action, this.onAction});

  final String text;
  final Color color;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    color: color.withValues(alpha: 0.12),
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: TextStyle(color: color, fontSize: 11)),
        ),
        if (action != null)
          EditorButton(
            label: action!,
            kind: EditorButtonKind.ghost,
            onPressed: onAction,
          ),
      ],
    ),
  );
}

/// A bar per frame, newest at the right; the budget as a line across.
class _FrameGraphPainter extends CustomPainter {
  _FrameGraphPainter({
    required this.values,
    required this.last,
    required this.budgetMs,
    required this.selected,
  });

  /// Milliseconds a frame; null where they aren't known yet.
  final List<double?> values;

  /// The newest frame's number.
  final int last;
  final double budgetMs;
  final int? selected;

  /// A short capture does not stretch to fill the width.
  static const int minSlots = 120;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = EditorTheme.surfaceDarker,
    );
    if (values.isEmpty) return;
    final worst = values.fold(0.0, (w, v) => math.max(w, v ?? 0));
    // Room above the budget line, so a frame on budget does not touch the
    // top; a piece far below it fills the graph all the same.
    final top = worst < budgetMs / 4
        ? math.max(worst * 1.25, 0.01)
        : math.max(worst, budgetMs * 2);
    final slot = size.width / math.max(values.length, minSlots);
    double y(double ms) =>
        size.height - (ms / top).clamp(0.0, 1.0) * (size.height - 4);

    for (var i = 0; i < values.length; i++) {
      final x = size.width - (values.length - i) * slot;
      final ms = values[i];
      if (i == selected) {
        canvas.drawRect(
          Rect.fromLTRB(x, 0, x + math.max(1, slot - 0.5), size.height),
          Paint()..color = EditorTheme.textPrimary.withValues(alpha: 0.18),
        );
      }
      if (ms == null) continue;
      canvas.drawRect(
        Rect.fromLTRB(x, y(ms), x + math.max(1, slot - 0.5), size.height),
        Paint()
          ..color = i == selected
              ? EditorTheme.textPrimary
              : ms > budgetMs
              ? EditorTheme.error
              : ms > budgetMs * 0.75
              ? EditorTheme.warning
              : EditorTheme.success.withValues(alpha: 0.8),
      );
    }

    final line = Paint()
      ..color = EditorTheme.textPrimary.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (final ms in top < budgetMs ? [top / 1.25] : [budgetMs, budgetMs * 2]) {
      if (ms > top) continue;
      canvas.drawLine(Offset(0, y(ms)), Offset(size.width, y(ms)), line);
      final label = TextPainter(
        text: TextSpan(
          text: '${ms.toStringAsFixed(ms < 1 ? 2 : 1)} ms',
          style: TextStyle(color: EditorTheme.textMuted, fontSize: 9),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label
        ..paint(canvas, Offset(4, math.max(0, y(ms) - label.height - 1)))
        ..dispose();
    }
  }

  // Flutter's times come late to frames already here: drawn again each
  // time, which is ten times a second at most.
  @override
  bool shouldRepaint(_FrameGraphPainter old) => true;
}
