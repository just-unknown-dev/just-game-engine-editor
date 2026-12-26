import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine_formats/just_game_engine_formats.dart';

import 'sound_imports.dart';
import 'sound_player.dart';

/// How a sound ships: one channel or as many as it has, how many samples a
/// second, silence cut off. It is drawn and heard as it is and as it ships.
///
/// Save writes the settings beside the sound (`<sound>.import.json`);
/// `just game cook` and `just game build --cook` go by them. The sound
/// itself, and the game while you work, stay as they are.
class SoundWorkspace extends StatefulWidget {
  /// The window for the sound at [path].
  const SoundWorkspace({
    super.key,
    required this.path,
    required this.imports,
    required this.player,
    required this.workspace,
    this.loadOnStart = true,
  });

  /// The id of its window.
  static const String workspaceId = 'sound';

  /// Its window, as the editor's own module contributes it.
  static WorkspaceDefinition get definition => WorkspaceDefinition(
    id: workspaceId,
    label: 'Sound',
    icon: Icons.graphic_eq_rounded,
    fileExtensions: [
      for (final ending in AssetKind.audio.endings) ending.substring(1),
    ],
    build: (context, workspace) => SoundWorkspace(
      path: workspace.path!,
      imports: SoundImports(root: PackageAssetPaths.of().root),
      player: () => SoundPlayer(workspace.scope.engine?.audio),
      workspace: workspace,
    ),
  );

  /// The sound, a project path.
  final String path;

  /// Where the settings are.
  final SoundImports imports;

  /// Makes what plays it; the window disposes it.
  final SoundPlayer Function() player;

  /// The editor's handle on the window.
  final WorkspaceContext workspace;

  /// Whether it reads the sound as it opens; a test calls
  /// [SoundWorkspaceState.load] itself instead.
  final bool loadOnStart;

  @override
  State<SoundWorkspace> createState() => SoundWorkspaceState();
}

/// A sound and what is drawn of it.
typedef _Sound = ({
  Uint8List file,
  int channels,
  int rate,
  int bits,
  double seconds,
  Float32List peaks,
});

/// The state of a [SoundWorkspace]; public for tests.
class SoundWorkspaceState extends State<SoundWorkspace> {
  late final AudioImportSettings _saved = widget.imports.settingsOf(
    widget.path,
  );
  late AudioImportSettings _settings = _saved;
  late final SoundPlayer _player = widget.player()..addListener(_changed);

  Uint8List? _file;
  _Sound? _sound, _shipped;
  Object? _error;
  bool _showFile = false, _making = false, _again = false, _silent = false;

  /// Whether the settings do anything to this sound: a `.wav`.
  bool get isWave => AudioImportSettings.appliesTo(widget.path);

  @override
  void initState() {
    super.initState();
    if (widget.loadOnStart) unawaited(load());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _player
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  /// Reads the sound, and makes it as it ships.
  Future<void> load() async {
    try {
      final file = await widget.imports.fileOf(widget.path).readAsBytes();
      if (!mounted) return;
      setState(() => _file = file);
      if (!isWave) return;
      final sound = await compute(_read, (file, const AudioImportSettings()));
      if (!mounted) return;
      setState(() => _sound = sound);
      await _make();
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  static _Sound _read((Uint8List, AudioImportSettings) job) {
    final file = WaveFile.cook(job.$1, job.$2);
    final wave = WaveFile.read(file);
    return (
      file: file,
      channels: wave.channels.length,
      rate: wave.sampleRate,
      bits: wave.bits,
      seconds: wave.seconds,
      peaks: wave.peaks(1200),
    );
  }

  Future<void> _make() async {
    if (_making) {
      _again = true;
      return;
    }
    final file = _file;
    if (file == null || !isWave) return;
    _making = true;
    try {
      do {
        _again = false;
        final made = await compute(_read, (file, _settings));
        if (!mounted) return;
        if (!_again) setState(() => _shipped = made);
      } while (_again);
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      _making = false;
    }
  }

  /// The one looked at and heard: as it ships, or the file.
  _Sound? get _shown => _showFile ? _sound : _shipped;

  /// Plays the one looked at, or stops it.
  Future<void> playOrStop() async {
    if (_player.isPlaying) return _player.stop();
    final bytes = _shown?.file ?? _file;
    if (bytes == null) return;
    final played = await _player.play(
      bytes,
      ending: widget.path.substring(widget.path.lastIndexOf('.')),
    );
    if (mounted) setState(() => _silent = !played);
  }

  @override
  Widget build(BuildContext context) =>
      ImportSettingsWindow<AudioImportSettings>(
        workspace: widget.workspace,
        icon: Icons.graphic_eq_rounded,
        title: 'Sound',
        path: widget.path,
        saved: _saved,
        isWritable: widget.imports.isWritable(widget.path),
        onSave: (settings) => widget.imports.save(widget.path, settings),
        onChanged: (settings) {
          _settings = settings;
          unawaited(_player.stop());
          unawaited(_make());
        },
        panel: _panel,
        preview: (context, _) => _preview(),
      );

  List<Widget> _panel(
    BuildContext context,
    AudioImportSettings s,
    void Function(AudioImportSettings) edit,
  ) {
    if (!isWave) {
      return [
        const EditorSectionHeader('In a release'),
        ImportSettingsWindow.note(
          'It ships as it is: this kind of file is packed already. Only a '
          '.wav can be made smaller here.',
        ),
      ];
    }
    return [
      const EditorSectionHeader('In a release'),
      ImportSettingsWindow.row(
        'Channels',
        EditorSegmented<bool>(
          value: s.mono,
          options: const [(false, 'As the file'), (true, 'Mono')],
          tooltips: const {
            true:
                'Half the size. A sound placed in the level is heard the '
                'same: where it is says which side it is on',
          },
          onChanged: (v) => edit(s.copyWith(mono: v)),
        ),
      ),
      ImportSettingsWindow.row(
        'Samples up to',
        EditorSegmented<int>(
          value: s.maxSampleRate,
          options: const [
            (11025, '11k'),
            (22050, '22k'),
            (32000, '32k'),
            (44100, '44k'),
            (0, 'Any'),
          ],
          tooltips: const {
            11025: 'A second: dull, for rumbles and distant sounds',
            22050: 'A second: enough for speech, steps and most effects',
            32000: 'A second: hard to tell from the file',
            44100: 'A second: as on a CD',
          },
          onChanged: (v) => edit(s.copyWith(maxSampleRate: v)),
        ),
      ),
      ImportSettingsWindow.row(
        'Cut silence',
        EditorToggle(
          value: s.trimSilence,
          label: 'Cut the silence off the ends',
          onChanged: (v) => edit(s.copyWith(trimSilence: v)),
        ),
      ),
      ImportSettingsWindow.note(
        'Applied by `just game build --cook`. While you work the game plays '
        'the file. In memory a sound shrinks as much as its file does.',
      ),
    ];
  }

  static String _size(int bytes) => bytes < 1 << 20
      ? '${(bytes / 1024).toStringAsFixed(bytes < 10240 ? 1 : 0)} KB'
      : '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';

  static String _kind(_Sound s) => [
    switch (s.channels) {
      1 => 'mono',
      2 => 'stereo',
      final n => '$n channels',
    },
    '${(s.rate / 1000).toStringAsFixed(s.rate % 1000 == 0 ? 0 : 2)} kHz',
    '${s.bits}-bit',
    '${s.seconds.toStringAsFixed(2)} s',
  ].join(', ');

  /// What shipping it so comes to, in a line.
  String get figures {
    final file = _file, sound = _sound, made = _shipped;
    if (file == null) return '';
    if (sound == null || made == null) return _size(file.length);
    final kind = _kind(_showFile ? sound : made);
    return file.length == made.file.length
        ? '$kind   ·   ${_size(file.length)}, as it is'
        : '$kind   ·   ${_size(file.length)} → ${_size(made.file.length)}';
  }

  Widget _preview() {
    if (_error case final error?) {
      return Center(
        child: ImportSettingsWindow.note('Could not read it: $error'),
      );
    }
    final shown = _shown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              EditorButton(
                label: _player.isPlaying ? 'Stop' : 'Play',
                icon: _player.isPlaying
                    ? Icons.stop_rounded
                    : Icons.play_arrow_rounded,
                onPressed: _file == null ? null : playOrStop,
              ),
              const SizedBox(width: 14),
              if (isWave)
                EditorSegmented<bool>(
                  value: _showFile,
                  options: const [(false, 'As it ships'), (true, 'The file')],
                  onChanged: (v) {
                    setState(() => _showFile = v);
                    unawaited(_player.stop());
                  },
                ),
              if (_silent)
                Expanded(
                  child: ImportSettingsWindow.note("It can't be played here."),
                ),
            ],
          ),
        ),
        Expanded(
          child: ColoredBox(
            color: PreviewLook.backdrop,
            child: !isWave
                ? Center(
                    child: Icon(
                      Icons.graphic_eq_rounded,
                      size: 72,
                      color: EditorTheme.textMuted,
                    ),
                  )
                : shown == null
                ? const PreviewLoader(label: 'Reading the sound…')
                : CustomPaint(
                    painter: _WavePainter(
                      shown.peaks,
                      // As long as the file is, so a trimmed one is seen to
                      // be shorter.
                      length: shown.seconds / math.max(_sound!.seconds, 1e-6),
                      color: EditorTheme.accent,
                      line: EditorTheme.border,
                    ),
                  ),
          ),
        ),
        SizedBox(
          height: 28,
          child: Center(child: ImportSettingsWindow.note(figures)),
        ),
      ],
    );
  }
}

/// A sound's loudness from its start to its end.
final class _WavePainter extends CustomPainter {
  _WavePainter(
    this.peaks, {
    required this.length,
    required this.color,
    required this.line,
  });

  final Float32List peaks;
  final double length;
  final Color color, line;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2, wide = (size.width - 24) * length;
    canvas.drawLine(
      Offset(12, middle),
      Offset(size.width - 12, middle),
      Paint()..color = line,
    );
    if (peaks.isEmpty) return;
    final path = Path()..moveTo(12, middle);
    double x(int i) => 12 + wide * i / peaks.length;
    for (var i = 0; i < peaks.length; i++) {
      path.lineTo(x(i), middle - peaks[i] * middle * 0.92);
    }
    for (var i = peaks.length - 1; i >= 0; i--) {
      path.lineTo(x(i), middle + peaks[i] * middle * 0.92);
    }
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.peaks != peaks || old.length != length || old.color != color;
}
