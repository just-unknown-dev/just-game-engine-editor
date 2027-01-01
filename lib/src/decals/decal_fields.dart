import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:just_editor_core/io.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show DecalAtlasData;

// The decal window's own fields: two numbers as one value or a random one
// between them (or always two, a span), the built-in decals to pick from,
// and a picture of a decal file for the Assets dock and the designer.

/// Two numbers: with [span] always both, a start and an end; otherwise one
/// value, or — with the shuffle on — a random one between two, as a decal's
/// size and turn are.
class DecalPairField extends StatelessWidget {
  /// A field for [value].
  const DecalPairField({
    super.key,
    required this.value,
    required this.onChanged,
    this.decimals = 2,
    this.min,
    this.max,
    this.unit = '',
    this.span = false,
  });

  /// What it shows: the smaller first.
  final (double, double) value;

  /// Told the pair kept, the smaller first.
  final ValueChanged<(double, double)> onChanged;

  /// Decimals each number is written with.
  final int decimals;

  /// The lowest and highest either end may be; none when null.
  final double? min, max;

  /// Written after the numbers: `m`, `°`, `s`.
  final String unit;

  /// Whether it is always two numbers (a start and an end), with no
  /// shuffle.
  final bool span;

  double _clamped(double v) {
    var x = v;
    if (min != null) x = math.max(min!, x);
    if (max != null) x = math.min(max!, x);
    return x;
  }

  (double, double) _ordered(double a, double b) => a <= b ? (a, b) : (b, a);

  @override
  Widget build(BuildContext context) {
    final (a, b) = value;
    final two = span || a != b;
    final muted = TextStyle(color: EditorTheme.textMuted, fontSize: 11);
    return Row(
      children: [
        Expanded(
          child: MiniNumberField(
            key: ValueKey('a:$a'),
            value: a,
            fractionDigits: decimals,
            onSubmitted: (v) {
              if (!v.isFinite) return;
              final x = _clamped(v);
              onChanged(two ? _ordered(x, b) : (x, x));
            },
          ),
        ),
        if (two) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text('–', style: muted),
          ),
          Expanded(
            child: MiniNumberField(
              key: ValueKey('b:$b'),
              value: b,
              fractionDigits: decimals,
              onSubmitted: (v) {
                if (!v.isFinite) return;
                onChanged(_ordered(a, _clamped(v)));
              },
            ),
          ),
        ],
        if (unit.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(unit, style: muted),
          ),
        if (!span)
          EditorIconButton(
            icon: two ? Icons.shuffle : Icons.trending_flat,
            tooltip: two
                ? 'Random between two: make it one value'
                : 'One value: make it random between two',
            isActive: two,
            iconSize: 14,
            size: 24,
            onTap: () =>
                onChanged(two ? (a, a) : (a, _clamped(a == 0 ? 1 : a * 1.5))),
          ),
      ],
    );
  }
}

/// The built-in decals as pictures, a name each, to pick one from.
class DecalSpriteGrid extends StatelessWidget {
  /// A grid with [sprite] picked.
  const DecalSpriteGrid({
    super.key,
    required this.sprite,
    required this.onChanged,
  });

  /// The decal's name, as decal files say it.
  final String sprite;

  /// Told the name picked.
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ui.Image?>(
    valueListenable: DecalSpritePictures.atlas,
    builder: (context, atlas, _) {
      DecalSpritePictures.make();
      return Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final name in DecalSprites.byName.keys)
            Tooltip(
              message: DecalSpritePictures.labelOf(name),
              child: InkWell(
                key: ValueKey('sprite:$name'),
                onTap: () => onChanged(name),
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: DecalSpritePictures.backdrop,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: name == sprite
                          ? EditorTheme.accent
                          : EditorTheme.border,
                      width: name == sprite ? 2 : 1,
                    ),
                  ),
                  child: atlas == null
                      ? Center(
                          child: Text(
                            name.substring(0, math.min(2, name.length)),
                            style: TextStyle(
                              color: EditorTheme.textMuted,
                              fontSize: 10,
                            ),
                          ),
                        )
                      : CustomPaint(
                          painter: DecalSpritePainter(
                            atlas,
                            DecalSprites.cellsOf(name).first,
                          ),
                        ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// The built-in decals' colour as one picture, made once (the engine's own
/// [DecalAtlasData], small): what the grids and the decal pictures draw.
abstract final class DecalSpritePictures {
  /// The picture, once made.
  static final ValueNotifier<ui.Image?> atlas = ValueNotifier(null);

  /// Pixels across a cell of [atlas].
  static const int cellSize = 64;

  /// What a decal is drawn over: a surface's grey, so dark marks and white
  /// paint both show.
  static const Color backdrop = Color(0xFF8A867F);

  static bool _making = false;

  /// Starts making [atlas], the first time asked.
  static void make() {
    if (_making || atlas.value != null) return;
    _making = true;
    final data = DecalAtlasData.build(cellSize: cellSize, maxLevels: 1);
    ui.decodeImageFromPixels(
      data.color.first,
      data.size,
      data.size,
      ui.PixelFormat.rgba8888,
      (image) => atlas.value = image,
    );
  }

  /// [sprite]'s cell in [atlas].
  static Rect cellOf(DecalSprite sprite) {
    final i = sprite.index;
    const cells = DecalAtlasData.cells;
    return Rect.fromLTWH(
      (i % cells) * cellSize.toDouble(),
      (i ~/ cells) * cellSize.toDouble(),
      cellSize.toDouble(),
      cellSize.toDouble(),
    );
  }

  /// [name] as a person reads it: `bulletHoleMetal` → `Bullet hole metal`.
  static String labelOf(String name) {
    final words = name
        .replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]!.toLowerCase()}')
        .trim();
    return words.isEmpty
        ? name
        : '${words[0].toUpperCase()}${words.substring(1)}';
  }
}

/// Paints one built-in decal's cell, tinted by [tint] (sRGB) and shown by
/// [opacity].
final class DecalSpritePainter extends CustomPainter {
  /// A painter of [sprite] from [atlas].
  DecalSpritePainter(
    this.atlas,
    this.sprite, {
    this.tint = const Color(0xFFFFFFFF),
    this.opacity = 1,
    this.aspect = 1,
  });

  /// The built-in decals' picture.
  final ui.Image atlas;

  /// The decal drawn.
  final DecalSprite sprite;

  /// Its tint.
  final Color tint;

  /// How much shows, 0–1.
  final double opacity;

  /// Height over width: drawn squeezed to it, within the square.
  final double aspect;

  @override
  void paint(Canvas canvas, Size size) {
    final area = (Offset.zero & size).deflate(3);
    final w = aspect >= 1 ? area.width / aspect : area.width;
    final h = aspect >= 1 ? area.height : area.height * aspect;
    canvas.drawImageRect(
      atlas,
      DecalSpritePictures.cellOf(sprite),
      Rect.fromCenter(center: area.center, width: w, height: h),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = tint == const Color(0xFFFFFFFF)
            ? null
            : ColorFilter.mode(tint, BlendMode.modulate)
        ..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0)),
    );
  }

  @override
  bool shouldRepaint(DecalSpritePainter old) =>
      !identical(old.atlas, atlas) ||
      old.sprite != sprite ||
      old.tint != tint ||
      old.opacity != opacity ||
      old.aspect != aspect;
}

/// The decal files of a project, read once each (again when they change):
/// what their pictures show.
final class DecalFileCache {
  /// The files under [root].
  DecalFileCache({required this.root});

  /// The editor [scope]'s, for its project: the same one wherever asked
  /// for.
  static DecalFileCache of(EditorScope scope) => scope.service(
    () => DecalFileCache(root: scope.projectRoot),
    dispose: (c) => c.revision.dispose(),
  );

  /// The project folder.
  final String root;

  final Map<String, Future<DecalFile?>> _read = {};
  final Map<String, DecalFile?> _known = {};

  /// Goes up whenever a file is forgotten: pictures of it are drawn again.
  final ValueNotifier<int> revision = ValueNotifier(0);

  /// [path]'s decal, read the first time asked; null when it can't be.
  Future<DecalFile?> fileOf(String path) => _read[path] ??= () async {
    DecalFile? read;
    try {
      final file = File(PackageAssetPaths.of(root).absolute(path));
      read = DecalFile.parse(await file.readAsString());
    } on Object {
      read = null;
    }
    _known[path] = read;
    return read;
  }();

  /// [path]'s decal if it has been read; null meanwhile (it starts being
  /// read) or when it can't be.
  DecalFile? known(String path) {
    if (_known.containsKey(path)) return _known[path];
    fileOf(path);
    return null;
  }

  /// Reads [path] again the next time asked.
  void forget(String path) {
    _known.remove(path);
    if (_read.remove(path) != null) revision.value++;
  }

  /// The bytes of the project file (or package asset) at [path].
  Future<Uint8List> readProjectFile(String path) =>
      File(PackageAssetPaths.of(root).absolute(path)).readAsBytes();
}

/// A picture of the decal file at [path]: its built-in decal tinted as it
/// is, or an image's mark for one drawn from an image.
class DecalThumbnail extends StatelessWidget {
  /// A picture of [path], [size] across, read through [files].
  const DecalThumbnail({
    super.key,
    required this.path,
    required this.files,
    this.size = 40,
  });

  /// The decal file.
  final String path;

  /// Where it is read.
  final DecalFileCache files;

  /// How wide (and tall) it is drawn.
  final double size;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: files.revision,
    builder: (context, _, _) => FutureBuilder<DecalFile?>(
      future: files.fileOf(path),
      builder: (context, snapshot) => ValueListenableBuilder<ui.Image?>(
        valueListenable: DecalSpritePictures.atlas,
        builder: (context, atlas, _) {
          DecalSpritePictures.make();
          final file = snapshot.data;
          final Widget inside;
          if (file == null || atlas == null) {
            inside = const SizedBox.shrink();
          } else if (file.texture.isNotEmpty) {
            inside = Icon(
              Icons.image_outlined,
              size: size * 0.5,
              color: Colors.white70,
            );
          } else {
            inside = CustomPaint(
              painter: DecalSpritePainter(
                atlas,
                DecalSprites.cellsOf(file.sprite).first,
                tint: Color(file.color),
                opacity: file.opacity,
                aspect: file.aspect,
              ),
            );
          }
          return Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: DecalSpritePictures.backdrop,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Center(
              child: SizedBox.square(dimension: size, child: inside),
            ),
          );
        },
      ),
    ),
  );
}
