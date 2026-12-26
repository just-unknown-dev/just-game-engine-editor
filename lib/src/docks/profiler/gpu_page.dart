import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_editor_core/host.dart';

import 'profiler_look.dart';
import 'profiler_session.dart';

/// What each part of a 3-D picture costs the GPU, found by drawing it
/// without each in turn: Flutter gives no timers of the GPU's own.
class GpuPage extends StatelessWidget {
  const GpuPage({super.key, required this.session});

  final ProfilerSession session;

  /// Less than this is as good as nothing, however quiet the computer.
  static const double _least = 0.03;

  @override
  Widget build(BuildContext context) {
    final costs = session.gpu;
    if (session.isMeasuring) {
      return const EditorEmptyState(
        icon: Icons.hourglass_top_rounded,
        title: 'Measuring…',
        hint:
            'The picture is drawn without each part in turn. It stands '
            'still for a few seconds.',
      );
    }
    void measure() => unawaited(session.measureGpu());
    if (costs == null) {
      return EditorEmptyState(
        icon: Icons.tune_rounded,
        title: 'Not measured yet',
        hint:
            'What the shadows, the lamps, the sky and each effect cost, for '
            'the 3-D view now on the screen. It stands still for a few '
            'seconds.',
        actionLabel: 'Measure',
        actionIcon: Icons.play_arrow_rounded,
        onAction: measure,
      );
    }
    final least = math.max(_least, costs.noiseMs);
    final most = costs.parts.fold(least, (m, p) => math.max(m, p.ms));
    final half = costs.halfPixelsMs;
    return Column(
      children: [
        EditorToolbar(
          children: [
            EditorButton(
              label: 'Measure again',
              icon: Icons.refresh_rounded,
              onPressed: measure,
            ),
            const SizedBox(width: 12),
            ProfilerFigure('picture', '${costs.width} × ${costs.height}'),
            ProfilerFigure('GPU', milliseconds(costs.gpuMs)),
            if (half != null)
              Tooltip(
                message:
                    'Near the whole: fewer pixels would not help. Near half: '
                    'the pixels are what cost.',
                child: ProfilerFigure(
                  'with half the pixels',
                  milliseconds(half),
                ),
              ),
            Tooltip(
              message:
                  'Near all of the GPU time: the graphics driver takes it, '
                  'not the GPU. Fewer draw calls help, fewer pixels do not.',
              child: ProfilerFigure(
                'handing it over',
                milliseconds(costs.submitMs),
              ),
            ),
            ProfilerFigure('recording it', milliseconds(costs.recordMs)),
          ],
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 6),
            children: [
              for (final part in costs.parts)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 180,
                        child: Text(
                          part.name,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: EditorTheme.textPrimary,
                            fontSize: 11,
                          ),
                        ),
                      ),
                      Expanded(
                        child: ProfilerBar(
                          share: math.max(0, part.ms) / most,
                          color: pieceColor(part.name),
                          height: 10,
                        ),
                      ),
                      SizedBox(
                        width: 150,
                        child: Text(
                          part.ms < least
                              ? 'too little to measure'
                              : '${milliseconds(part.ms)} · '
                                    '${(part.ms / costs.gpuMs * 100).round()}%',
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            color: part.ms < least
                                ? EditorTheme.textMuted
                                : EditorTheme.textSecondary,
                            fontSize: 11,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Text(
                  'How much sooner the picture is done without each part, '
                  'give or take ${milliseconds(costs.noiseMs)}. Parts share '
                  'work, so they do not add up to the whole.',
                  style: TextStyle(color: EditorTheme.textMuted, fontSize: 10),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
