import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine.dart';

import '../dock_widgets.dart';
import 'profiler_look.dart';
import 'profiler_session.dart';

/// What the game holds in memory: its pools at the left, the things in
/// them at the right, the largest first.
class MemoryPage extends StatefulWidget {
  const MemoryPage({super.key, required this.session});

  final ProfilerSession session;

  @override
  State<MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends State<MemoryPage> {
  /// The pool whose things are listed; null for all of them.
  String? _pool;
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final report = widget.session.memory;
    if (report == null) {
      return EditorEmptyState(
        icon: Icons.memory_rounded,
        title: 'Not looked at yet',
        hint: 'The models, textures, sounds and levels the game holds.',
        actionLabel: 'Look now',
        actionIcon: Icons.refresh_rounded,
        onAction: () => unawaited(widget.session.readMemory()),
      );
    }
    final pools = [...report.pools]
      ..sort((a, b) => b.stats.bytes.compareTo(a.stats.bytes));
    final words = _search.toLowerCase();
    final held = [
      for (final pool in pools)
        if (_pool == null || pool.stats.name == _pool)
          for (final use in pool.largest)
            if (use.name.toLowerCase().contains(words))
              (pool: pool.stats.name, use: use),
    ]..sort((a, b) => b.use.bytes.compareTo(a.use.bytes));
    final picked = pools.where((p) => p.stats.name == _pool).firstOrNull;
    return Column(
      children: [
        EditorToolbar(
          children: [
            EditorIconButton(
              icon: Icons.refresh_rounded,
              tooltip: 'Look again',
              onTap: () => unawaited(widget.session.readMemory()),
            ),
            EditorSearchField(
              hint: 'Find a model, a texture…',
              onChanged: (text) => setState(() => _search = text),
            ),
            const SizedBox(width: 12),
            ProfilerFigure('held', megabytes(report.bytes)),
            ProfilerFigure('shown', '${held.length}'),
          ],
        ),
        Expanded(
          child: Row(
            children: [
              SizedBox(
                width: 260,
                child: ListView(
                  children: [
                    _poolRow(null, report.bytes, null, report.bytes),
                    for (final pool in pools)
                      _poolRow(
                        pool.stats.name,
                        pool.stats.bytes,
                        pool.stats.maxBytes,
                        report.bytes,
                      ),
                  ],
                ),
              ),
              const EditorDivider(vertical: true),
              Expanded(
                child: DockTable<({String pool, MemoryUse use})>(
                  rows: held,
                  empty: EditorEmptyState(
                    icon: Icons.memory_rounded,
                    title: words.isNotEmpty
                        ? 'Nothing called that'
                        : (picked?.stats.bytes ?? 0) > 0
                        ? 'This pool only says how much it holds in all'
                        : 'Nothing held',
                  ),
                  columns: [
                    DockColumn(
                      label: 'Name',
                      flex: 5,
                      text: (h) => h.use.name,
                      tooltip: (h) => h.use.name,
                    ),
                    DockColumn(
                      label: 'Pool',
                      flex: 2,
                      text: (h) => h.pool,
                      color: (h) => pieceColor(h.pool),
                    ),
                    DockColumn(
                      label: 'Size',
                      numeric: true,
                      text: (h) => megabytes(h.use.bytes),
                      sortKey: (h) => h.use.bytes,
                    ),
                    DockColumn(
                      label: 'In use',
                      numeric: true,
                      text: (h) => h.use.used ? 'yes' : 'no',
                      color: (h) => h.use.used ? null : EditorTheme.textMuted,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _poolRow(String? name, int bytes, int? most, int all) {
    final selected = _pool == name;
    final color = name == null ? EditorTheme.textSecondary : pieceColor(name);
    // Of its limit where it has one, else of all that is held.
    final share = bytes / (most ?? (all == 0 ? 1 : all));
    return Material(
      color: selected ? EditorTheme.selectionBg : Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _pool = name),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      name ?? 'Everything',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: EditorTheme.textPrimary,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  Text(
                    most == null
                        ? megabytes(bytes)
                        : '${megabytes(bytes)} of ${megabytes(most)}',
                    style: TextStyle(
                      color: EditorTheme.textSecondary,
                      fontSize: 10,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              ProfilerBar(
                share: share,
                color: most != null && share > 1 ? EditorTheme.error : color,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
