import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

import 'texture_imports.dart';

/// How a picture 3-D materials use ships: its largest size and how it is
/// packed, seen as it will look on each kind of device.
///
/// Save writes the settings beside the picture (`<picture>.import.json`);
/// `just game cook` and `just game build --cook` go by them. The picture
/// itself, and the game while you work, stay as they are.
class TextureWorkspace extends StatefulWidget {
  /// The window for the picture at [path].
  const TextureWorkspace({
    super.key,
    required this.path,
    required this.imports,
    required this.workspace,
    this.loadOnStart = true,
  });

  /// The picture, a project path.
  final String path;

  /// Where the settings are.
  final TextureImports imports;

  /// The editor's handle on the window.
  final WorkspaceContext workspace;

  /// Whether it reads the picture as it opens; a test calls
  /// [TextureWorkspaceState.load] itself instead.
  final bool loadOnStart;

  @override
  State<TextureWorkspace> createState() => TextureWorkspaceState();
}

/// The state of a [TextureWorkspace]; public for tests.
class TextureWorkspaceState extends State<TextureWorkspace> {
  late final TextureImportSettings _saved = widget.imports.settingsOf(widget.path);
  late TextureImportSettings _settings = _saved;

  /// What the devices looked at sample: ETC2 on phones, BC7 on Macs, plain
  /// pixels on Windows and the web.
  TextureCompression get device => _device;
  TextureCompression _device = TextureCompression.etc2;

  Uint8List? _file;
  List<TextureUse> _uses = const [];
  ui.Image? _picture, _shippedPicture;

  /// The picture as it ships with the settings as they are now; null while
  /// it is made.
  ShippedTexture? get shipped => _shipped;
  ShippedTexture? _shipped;

  Object? _error;
  bool _showFile = false, _making = false, _again = false;

  @override
  void initState() {
    super.initState();
    if (widget.loadOnStart) unawaited(load());
  }

  @override
  void dispose() {
    _picture?.dispose();
    _shippedPicture?.dispose();
    super.dispose();
  }

  /// Reads the picture, finds what uses it, and makes it as it ships.
  Future<void> load() async {
    try {
      final file = await PackageAssetPaths.of(widget.imports.root).file(widget.path).readAsBytes();
      final uses = await widget.imports.usesOf(widget.path);
      final codec = await ui.instantiateImageCodec(file);
      final picture = (await codec.getNextFrame()).image;
      codec.dispose();
      if (!mounted) return picture.dispose();
      setState(() {
        _file = file;
        _uses = uses;
        _picture = picture;
      });
      await _make();
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  /// Looks at it on another kind of device.
  void lookOn(TextureCompression device) {
    if (device == _device) return;
    setState(() => _device = device);
    unawaited(_make());
  }

  // Its colours are averaged as light where any material uses it as one.
  bool get _srgb => _uses.isEmpty || _uses.any((u) => u.srgb);

  Future<void> _make() async {
    if (_making) {
      _again = true;
      return;
    }
    final file = _file;
    if (file == null) return;
    _making = true;
    setState(() => _shipped = null);
    try {
      do {
        _again = false;
        final made = await TextureImports.ship(file, srgb: _srgb, settings: _settings, platform: _device);
        if (_again) continue;
        final picture = await _imageOf(made);
        if (!mounted) return picture.dispose();
        setState(() {
          _shippedPicture?.dispose();
          _shippedPicture = picture;
          _shipped = made;
        });
      } while (_again && mounted);
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      _making = false;
    }
  }

  static Future<ui.Image> _imageOf(ShippedTexture texture) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      texture.pixels,
      texture.width,
      texture.height,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  @override
  Widget build(BuildContext context) => ImportSettingsWindow<TextureImportSettings>(
    workspace: widget.workspace,
    icon: Icons.texture_rounded,
    title: 'Texture',
    path: widget.path,
    saved: _saved,
    isWritable: widget.imports.isWritable(widget.path),
    onSave: (settings) => widget.imports.save(widget.path, settings),
    onChanged: (settings) {
      _settings = settings;
      unawaited(_make());
    },
    panel: _panel,
    preview: (context, _) => _preview(),
  );

  List<Widget> _panel(
    BuildContext context,
    TextureImportSettings s,
    void Function(TextureImportSettings) edit,
  ) => [
    const EditorSectionHeader('In a release'),
    ImportSettingsWindow.row(
      'Largest side',
      EditorSegmented<int>(
        value: s.maxSize,
        options: const [(256, '256'), (512, '512'), (1024, '1K'), (2048, '2K'), (0, 'Any')],
        onChanged: (v) => edit(s.copyWith(maxSize: v)),
      ),
    ),
    ImportSettingsWindow.row(
      'Compression',
      EditorSegmented<TextureCompression>(
        value: s.compression,
        options: const [
          (TextureCompression.auto, 'Auto'),
          (TextureCompression.none, 'None'),
          (TextureCompression.etc2, 'ETC2'),
          (TextureCompression.bc7, 'BC7'),
        ],
        tooltips: const {
          TextureCompression.auto: 'As each platform does best: ETC2 on phones, BC7 on Macs, none on Windows and the web',
          TextureCompression.none: 'Never packed: the sharpest, and 4 to 8 times the GPU memory',
          TextureCompression.etc2: 'Packed for phones, on every platform',
          TextureCompression.bc7: 'Packed for Macs, on every platform',
        },
        onChanged: (v) => edit(s.copyWith(compression: v)),
      ),
    ),
    ImportSettingsWindow.note(
      'Applied by `just game build --cook`. While you work the picture stays as it is.',
    ),
    const EditorSectionHeader('Used by'),
    if (_file == null)
      ImportSettingsWindow.note('Looking…')
    else if (_uses.isEmpty)
      ImportSettingsWindow.note(
        'No 3-D material. Only their maps are packed: a sprite, or a picture '
        'the game reads by its name, ships as it is.',
      )
    else
      for (final use in _uses)
        ImportSettingsWindow.note(
          '${use.material.split('/').last} · ${use.map}',
        ),
  ];

  static String _size(int bytes) =>
      bytes < 1 << 20 ? '${(bytes / 1024).toStringAsFixed(0)} KB' : '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';

  /// What shipping it so comes to, in a line.
  String get figures {
    final file = _file, picture = _picture, made = _shipped;
    if (file == null || picture == null || made == null) return '';
    // Plain pixels with their smaller copies: a third more.
    final plain = picture.width * picture.height * 4 * 4 ~/ 3;
    final size = '${picture.width} × ${picture.height}';
    final next = '${made.width} × ${made.height}';
    return [
      size == next ? size : '$size → $next',
      'GPU memory ${_size(plain)} → ${_size(made.gpuBytes)}',
      'file ${_size(file.length)} → ${_size(made.fileBytes)}',
      if (!made.isPacked && _settings.compression.or(_device) != TextureCompression.none) 'too small to pack',
    ].join('   ·   ');
  }

  Widget _preview() {
    if (_error case final error?) {
      return Center(child: ImportSettingsWindow.note('Could not read it: $error'));
    }
    final picture = _picture, made = _shippedPicture;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              EditorSegmented<bool>(
                value: _showFile,
                options: const [(false, 'As it ships'), (true, 'The file')],
                onChanged: (v) => setState(() => _showFile = v),
              ),
              const SizedBox(width: 14),
              EditorSegmented<TextureCompression>(
                value: _device,
                options: const [
                  (TextureCompression.etc2, 'Android, iOS'),
                  (TextureCompression.bc7, 'Mac'),
                  (TextureCompression.none, 'Windows, web'),
                ],
                onChanged: lookOn,
              ),
            ],
          ),
        ),
        Expanded(
          child: ColoredBox(
            color: PreviewLook.backdrop,
            child: picture == null || made == null
                ? const PreviewLoader(label: 'Reading the picture…')
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      // One view over both, so switching compares the same
                      // spot.
                      InteractiveViewer(
                        maxScale: 40,
                        child: Center(
                          child: AspectRatio(
                            aspectRatio: picture.width / picture.height,
                            child: RawImage(
                              image: _showFile ? picture : made,
                              fit: BoxFit.fill,
                              filterQuality: FilterQuality.none,
                            ),
                          ),
                        ),
                      ),
                      if (_shipped == null)
                        const Align(
                          alignment: Alignment.topRight,
                          child: Padding(
                            padding: EdgeInsets.all(12),
                            child: PreviewLoader(label: 'Packing…'),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
        SizedBox(height: 28, child: Center(child: ImportSettingsWindow.note(figures))),
      ],
    );
  }
}
