import 'package:flutter/foundation.dart' show internal;
import 'package:just_editor_core/host.dart' show AssistantRefusal;
import 'package:just_game_engine/just_game_engine.dart';

/// Checks the values an assistant gives for a component's settings against
/// the component's own definition, before any is written.
///
/// Loading a scene is forgiving: a number past its limit is brought back to
/// it, an unknown choice reads as the first one. For an assistant that
/// would be a change it never asked for, so here each is refused, with what
/// would do.
@internal
abstract final class BridgeValues {
  /// [json] as [field] saves it, made whole from the value it has [now]: a
  /// vector's missing axes, a colour written `#RRGGBB`. Throws an
  /// [AssistantRefusal] when [field] of [type] cannot be set to it.
  static Object? settle(
    String type,
    FieldDefinition field,
    Object? json, {
    Object? now,
    FieldHint? hint,
  }) {
    Never refuse(String why) =>
        throw AssistantRefusal('$type.${field.name} $why.');

    if (field.write == null || hint?.editable == false) {
      refuse('is read-only');
    }
    if (json == null) {
      if (now == null) return null;
      refuse('cannot be null: it is ${describe(field, hint: hint)['kind']}');
    }
    final kind = field.kind;
    final value = switch (kind) {
      BooleanFieldType() =>
        json is bool
            ? json
            : refuse('must be true or false, not ${_say(json)}'),
      IntegerFieldType() => _whole(field, json, refuse),
      DecimalFieldType() => _number(field, json, refuse),
      TextFieldType() ||
      AssetRefFieldType() ||
      EntityRefFieldType() ||
      TagRefFieldType() ||
      SpawnerRefFieldType() =>
        json is String ? json : refuse('must be text, not ${_say(json)}'),
      EnumFieldType(:final names) =>
        json is String && names.contains(json)
            ? json
            : refuse('must be one of ${names.join(', ')}, not ${_say(json)}'),
      ColorFieldType() => _color(json, refuse),
      ListFieldType() =>
        json is List ? json : refuse('must be a list, not ${_say(json)}'),
      MapFieldType() =>
        json is Map ? json : refuse('must be an object, not ${_say(json)}'),
      EulerFieldType() when json is num => {'x': 0, 'y': 0, 'z': json},
      _ when kind.channels.isNotEmpty => _axes(
        kind.channels,
        json,
        now,
        refuse,
      ),
      _ => json,
    };
    // Whatever the kind — a module's own included — it must come back from
    // a save as it was given.
    final Object? back;
    try {
      back = kind.encodeAny(kind.decodeAny(value, field.constraints));
    } on Object catch (error) {
      refuse('cannot be ${_say(value)}: $error');
    }
    if (back == null || !same(value, back)) {
      refuse(
        'cannot be ${_say(value)}'
        '${back == null ? '' : ': it would be saved as ${_say(back)}'}',
      );
    }
    return value;
  }

  /// What [field] takes, for an assistant: its kind, limits and choices.
  static Map<String, Object?> describe(
    FieldDefinition field, {
    FieldHint? hint,
  }) {
    final kind = field.kind;
    final readOnly = field.write == null || hint?.editable == false;
    return {
      'name': field.name,
      'kind': switch (kind) {
        EnumFieldType() => 'choice',
        EulerFieldType() => 'angles in radians {x, y, z}',
        ColorFieldType() => 'colour (#RRGGBB or #AARRGGBB)',
        _ when kind.channels.isNotEmpty =>
          'numbers {${kind.channels.join(', ')}}',
        _ => kind.id,
      },
      if (kind is EnumFieldType) 'choices': kind.names,
      'min': ?field.min,
      'max': ?field.max,
      if (readOnly) 'readOnly': true,
      'about': ?hint?.description,
    };
  }

  static num _whole(
    FieldDefinition field,
    Object json,
    Never Function(String why) refuse,
  ) {
    final n = _number(field, json, refuse);
    if (n != n.truncateToDouble()) {
      refuse('must be a whole number, not ${_say(json)}');
    }
    return n.toInt();
  }

  static num _number(
    FieldDefinition field,
    Object json,
    Never Function(String why) refuse,
  ) {
    if (json is! num || !json.isFinite) {
      refuse('must be a number, not ${_say(json)}');
    }
    final min = field.min, max = field.max;
    if ((min != null && json < min) || (max != null && json > max)) {
      refuse(switch ((min, max)) {
        (final a?, final b?) => 'must be from $a to $b, not $json',
        (final a?, _) => 'must be at least $a, not $json',
        (_, final b) => 'must be at most $b, not $json',
      });
    }
    return json;
  }

  static final _hex = RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$');

  static int _color(Object json, Never Function(String why) refuse) {
    if (json is int && json >= 0 && json <= 0xFFFFFFFF) return json;
    if (json is String && _hex.hasMatch(json)) {
      final digits = json.substring(1);
      return int.parse(digits.length == 6 ? 'ff$digits' : digits, radix: 16);
    }
    refuse('must be a colour, "#RRGGBB" or "#AARRGGBB", not ${_say(json)}');
  }

  static Map<String, Object?> _axes(
    List<String> axes,
    Object json,
    Object? now,
    Never Function(String why) refuse,
  ) {
    if (json is! Map) {
      refuse('must be {${axes.join(', ')}}, not ${_say(json)}');
    }
    for (final MapEntry(:key, :value) in json.entries) {
      if (!axes.contains(key)) {
        refuse('has ${axes.join(', ')}, and no "$key"');
      }
      if (value is! num || !value.isFinite) {
        refuse('must have a number for $key, not ${_say(value)}');
      }
    }
    return {
      for (final axis in axes)
        axis: json[axis] ?? (now is Map ? now[axis] : null) ?? 0,
    };
  }

  /// Whether [a] and [b] are the same JSON, a number and what a 32-bit
  /// float keeps of it taken as the same.
  static bool same(Object? a, Object? b) => switch ((a, b)) {
    (final num a, final num b) =>
      (a - b).abs() <= 1e-5 * (1 + a.abs() + b.abs()),
    (final List<Object?> a, final List<Object?> b) =>
      a.length == b.length &&
          [for (var i = 0; i < a.length; i++) same(a[i], b[i])].every(_isTrue),
    (final Map<Object?, Object?> a, final Map<Object?, Object?> b) =>
      a.length == b.length &&
          a.keys.every((k) => b.containsKey(k) && same(a[k], b[k])),
    _ => a == b,
  };

  static bool _isTrue(bool v) => v;

  /// [value] as an assistant wrote it, short.
  static String _say(Object? value) {
    final text = value is String ? '"$value"' : '$value';
    return text.length <= 80 ? text : '${text.substring(0, 77)}…';
  }
}
