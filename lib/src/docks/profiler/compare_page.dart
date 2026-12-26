import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine.dart';

import '../dock_widgets.dart';
import 'frame_capture.dart';
import 'profiler_look.dart';
import 'profiler_session.dart';

/// The frames now shown beside a recording: what grew, what shrank.
class ComparePage extends StatefulWidget {
  const ComparePage({super.key, required this.session});

  final ProfilerSession session;

  @override
  State<ComparePage> createState() => _ComparePageState();
}

class _ComparePageState extends State<ComparePage> {
  ProfilerSession get _session => widget.session;

  // Comparing walks every piece of every frame: once a second while they
  // come, not at every drawing of the page.
  Object? _of;
  ProfileCapture? _after;
  List<ProfileDifference> _differences = const [];

  void _compare(ProfileCapture before) {
    final samples = _session.capture.samples;
    final of = (
      before,
      _session.capture.recording,
      _session.capture.paused,
      samples.isEmpty ? null : samples.last.number ~/ 60,
    );
    if (of == _of) return;
    _of = of;
    final after = _after = _session.capture.toRecording('Now');
    _differences = samples.isEmpty
        ? const []
        : ProfileCapture.compare(before, after);
  }

  void _keepNow() => _session.before = _session.capture.toRecording(
    _session.capture.recording ??
        'The frames kept at ${TimeOfDay.now().format(context)}',
  );

  Future<void> _pick(BuildContext button) async {
    final saved = await _session.saved();
    if (!button.mounted) return;
    final picked = await showEditorMenuBelow<Object>(button, [
      if (_session.capture.samples.isNotEmpty)
        editorMenuItem('now', 'The frames shown now'),
      editorMenuHeading(saved.isEmpty ? 'No recordings yet' : 'Recordings'),
      for (final one in saved.take(20)) editorMenuItem(one, one.name),
    ]);
    if (picked is SavedRecording) {
      final before = await _session.read(picked);
      if (before != null) _session.before = before;
    } else if (picked != null && mounted) {
      _keepNow();
    }
  }

  @override
  Widget build(BuildContext context) {
    final before = _session.before;
    if (before == null) {
      return Builder(
        builder: (context) => EditorEmptyState(
          icon: Icons.compare_arrows_rounded,
          title: 'Nothing to compare with yet',
          hint:
              'Keep a recording, change something, and see here what it did '
              'to every piece of the frame.',
          actionLabel: 'Compare with…',
          actionIcon: Icons.folder_open_rounded,
          onAction: () => unawaited(_pick(context)),
        ),
      );
    }
    _compare(before);
    final after = _after!;
    return Column(
      children: [
        EditorToolbar(
          children: [
            Builder(
              builder: (button) => EditorChip(
                label: before.name,
                icon: Icons.history_rounded,
                tooltip: [
                  'What the frames are compared with',
                  for (final MapEntry(:key, :value) in before.about.entries)
                    '$key: $value',
                ].join('\n'),
                selected: true,
                onTap: () => unawaited(_pick(button)),
              ),
            ),
            EditorIconButton(
              icon: Icons.close_rounded,
              tooltip: 'Compare with nothing',
              onTap: () => _session.before = null,
            ),
            const SizedBox(width: 12),
            for (final measure in FrameMeasure.values)
              if ((before.stat(measure.of), after.stat(measure.of)) case (
                final a?,
                final b?,
              ))
                _figure(measure.label, a, b),
          ],
        ),
        Expanded(
          child: DockTable<ProfileDifference>(
            rows: _differences,
            empty: const EditorEmptyState(
              icon: Icons.speed_rounded,
              title: 'No frames to compare yet',
              hint: 'Press Play.',
            ),
            columns: [
              DockColumn(
                label: 'Piece',
                flex: 3,
                text: (d) => d.name,
                color: (d) => pieceColor(d.name),
              ),
              DockColumn(
                label: 'Before',
                numeric: true,
                text: (d) => _ms(d.before),
                sortKey: (d) => d.before ?? 0,
              ),
              DockColumn(
                label: 'Now',
                numeric: true,
                text: (d) => _ms(d.after),
                sortKey: (d) => d.after ?? 0,
              ),
              DockColumn(
                label: 'Change ms',
                numeric: true,
                text: (d) => _signed(d.ms, 3),
                sortKey: (d) => d.ms,
                color: (d) => _verdict(d.ms, d.before ?? 0),
              ),
              DockColumn(
                label: 'Change',
                numeric: true,
                text: (d) => switch (d) {
                  ProfileDifference(before: null) => 'new',
                  ProfileDifference(after: null) => 'gone',
                  ProfileDifference(:final share?) =>
                    '${_signed(share * 100, 0)}%',
                  _ => '–',
                },
                sortKey: (d) => d.share ?? 0,
                color: (d) => _verdict(d.ms, d.before ?? 0),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _ms(double? ms) => ms == null ? '–' : ms.toStringAsFixed(3);

  static String _signed(double n, int places) =>
      '${n > 0 ? '+' : ''}${n.toStringAsFixed(places)}';

  /// Red for slower, green for faster, neither for what is likely chance.
  static Color? _verdict(double ms, double before) =>
      ms.abs() < 0.02 || ms.abs() < before * 0.05
      ? null
      : ms > 0
      ? EditorTheme.error
      : EditorTheme.success;

  Widget _figure(String label, ProfileStat a, ProfileStat b) => Tooltip(
    message:
        '95% of frames within ${milliseconds(a.p95)}, now '
        '${milliseconds(b.p95)}\nWorst ${milliseconds(a.worst)}, now '
        '${milliseconds(b.worst)}',
    child: ProfilerFigure(
      label,
      '${a.average.toStringAsFixed(2)} → ${milliseconds(b.average)}',
      color: _verdict(b.average - a.average, a.average),
    ),
  );
}
