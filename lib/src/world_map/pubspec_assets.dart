import 'package:just_editor_core/io.dart';

/// The asset folders a project's `pubspec.yaml` lists under `flutter:`
/// `assets:` — what a game ships.
abstract final class PubspecAssets {
  /// Lists [folder] (`assets/streaming/`) in the pubspec of the project at
  /// [projectRoot] when it is not listed yet; true when it was added. A
  /// project with no pubspec is left alone.
  static Future<bool> ensure(String projectRoot, String folder) async {
    final file = File('$projectRoot/pubspec.yaml');
    if (!file.existsSync()) return false;
    final text = await file.readAsString();
    final updated = withFolder(text, folder);
    if (updated == text) return false;
    await file.writeAsString(updated, flush: true);
    return true;
  }

  /// [pubspec] with [folder] listed under `flutter:` `assets:` (made when
  /// missing); [pubspec] itself when it is listed already.
  static String withFolder(String pubspec, String folder) {
    final want = folder.endsWith('/') ? folder : '$folder/';
    final lines = pubspec.split('\n');
    final listed = RegExp(
      '^\\s*-\\s*(path:\\s*)?${RegExp.escape(want)}?\\s*\$',
    );
    final bare = RegExp(
      '^\\s*-\\s*(path:\\s*)?${RegExp.escape(want.substring(0, want.length - 1))}\\s*\$',
    );
    if (lines.any((l) => listed.hasMatch(l) || bare.hasMatch(l)))
      return pubspec;
    final flutter = lines.indexWhere((l) => l.trimRight() == 'flutter:');
    if (flutter < 0)
      return '${pubspec.trimRight()}\n\nflutter:\n  assets:\n    - $want\n';
    // the flutter section: up to the next line at the left edge
    var end = flutter + 1;
    while (end < lines.length &&
        (lines[end].isEmpty ||
            lines[end].startsWith(' ') ||
            lines[end].startsWith('#'))) {
      end++;
    }
    final assets = lines.indexWhere(
      (l) => RegExp(r'^\s+assets:\s*$').hasMatch(l),
      flutter + 1,
    );
    if (assets < 0 || assets >= end) {
      lines.insert(flutter + 1, '  assets:\n    - $want');
      return lines.join('\n');
    }
    // after the list's last entry
    final indent = RegExp(r'^\s*').stringMatch(lines[assets])!.length;
    var at = assets + 1;
    var item = '${' ' * (indent + 2)}- ';
    while (at < end) {
      final l = lines[at];
      final m = RegExp(r'^(\s*)-\s').firstMatch(l);
      if (m != null && m.group(1)!.length > indent) {
        item = '${m.group(1)}- ';
        at++;
        continue;
      }
      if (l.trim().isEmpty || l.trim().startsWith('#')) {
        at++;
        continue;
      }
      break;
    }
    // back over blank lines and comments after the list
    while (at > assets + 1 &&
        (lines[at - 1].trim().isEmpty ||
            lines[at - 1].trim().startsWith('#'))) {
      at--;
    }
    lines.insert(at, '$item$want');
    return lines.join('\n');
  }
}
