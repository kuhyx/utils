import 'dart:io';

import 'package:music_theory/src/compose.dart';
import 'package:music_theory/src/demo_support.dart';
import 'package:music_theory/src/demos.dart';
import 'package:music_theory/src/manifest.dart';
import 'package:music_theory/src/recipe.dart';
import 'package:music_theory/src/score.dart';
import 'package:music_theory/src/sfx.dart';
import 'package:music_theory/src/sfx_presets.dart';
import 'package:music_theory/src/sfx_render.dart';
import 'package:music_theory/src/synth.dart';
import 'package:music_theory/src/wav.dart';
import 'package:music_theory/src/words.dart';
import 'package:python_compat/arguments.dart';
import 'package:python_compat/python_compat.dart';

const String _usage = '''
usage: list
       explain <demo | all>
       demo <demo | all> --out DIR
       render (--recipe FILE | --score FILE) --out WAV [--manifest FILE]
              [--degrade AMOUNT]
       sfx --out DIR [--sample-rate 22050 | 44100] [--only NAME ...]
''';

const String _help =
    '''
$_usage
list     every demo and its section of the article
explain  the numbers of a demo, without a sound
demo     a demo as a WAV file, and its numbers
render   a recipe (JSON) or a score (text) as a WAV file
sfx      the sound effects as WAV files, with a manifest

  --manifest FILE   add how the file was made to this JSON file
  --degrade AMOUNT  0 is clean, 1 is ruined; for a recipe only
  --only NAME       just this sound effect; more than once is fine
''';

const List<Place> _demo = [(name: 'name', kind: Kind.text, optional: false)];
const Option _out = Option(required: true);

const Map<String, Arguments> _commands = {
  'list': Arguments(),
  'explain': Arguments(places: _demo),
  'demo': Arguments(places: _demo, options: {'--out': _out}),
  'render': Arguments(
    options: {
      '--recipe': Option(),
      '--score': Option(),
      '--out': _out,
      '--manifest': Option(),
      '--degrade': Option(kind: Kind.number),
    },
  ),
  'sfx': Arguments(
    options: {
      '--out': _out,
      '--sample-rate': Option(kind: Kind.integer),
      '--only': Option(again: true),
    },
  ),
};

typedef _Call = ({String verb, Map<String, Object> values});

void _choose(String argument, Object value, Iterable<Object> allowed) {
  if (allowed.contains(value)) return;
  throw UsageError(
    'argument $argument: invalid choice: ${pythonWords(value)} '
    '(choose from ${allowed.join(', ')})',
  );
}

_Call _read(List<String> arguments) {
  final verb = arguments.firstOrNull;
  if (verb == null) {
    throw const UsageError('the following arguments are required: command');
  }
  if (verb == '-h' || verb == '--help') throw const HelpAsked();
  _choose('command', verb, _commands.keys);
  final (:values, rest: _, :unknown) = _commands[verb]!.read(
    arguments.sublist(1),
  );
  if (unknown.isNotEmpty) {
    throw UsageError('unrecognized arguments: ${unknown.join(' ')}');
  }
  if (verb == 'render') {
    final sources = ['--recipe', '--score'].where(values.containsKey);
    if (sources.isEmpty) {
      throw const UsageError(
        'one of the arguments --recipe --score is required',
      );
    }
    if (sources.length > 1) {
      throw const UsageError(
        'argument --score: not allowed with argument --recipe',
      );
    }
  }
  if (values['--sample-rate'] case final int rate) {
    _choose('--sample-rate', rate, const [musicSampleRate, sfxSampleRate]);
  }
  if (values['--only'] case final List<Object> names) {
    for (final name in names) {
      _choose('--only', name, sfxPresets.keys);
    }
  }
  return (verb: verb, values: values);
}

/// Trouble that is part of the answer: Python prints it with the results.
class _Refused implements Exception {
  const _Refused(this.message);

  final String message;
}

void _tell(Demo demo, StringSink out) {
  out.writeln('[${demo.section}] ${demo.name}');
  for (final fact in demo.facts) {
    out.writeln('  $fact');
  }
}

void _demos(String name, PythonPath folder, StringSink out) {
  for (final (index, demo) in demosFor(name).map(buildDemo).indexed) {
    final number = '${index + 1}'.padLeft(2, '0');
    final path = folder / '${number}_${demo.name}.wav';
    writeWav(path.text, demo.signal);
    _tell(demo, out);
    out.writeln('  hear it: ${playCommand(path.text)}');
  }
}

typedef _Piece = ({Signal signal, Map<String, Object> recipe, int sampleRate});

_Piece _fromRecipe(PythonPath path, double? degrade) {
  final data = pythonJsonDecode(textOf(path));
  if (data is! Map<String, Object?>) {
    throw _Refused('$path does not hold a recipe object');
  }
  final recipe = Recipe.fromJson(data).copyWith(degrade: degrade);
  return (
    signal: composeRecipe(recipe),
    recipe: recipe.toJson(),
    sampleRate: recipe.sampleRate,
  );
}

_Piece _fromScore(PythonPath path, double? degrade) {
  if (degrade != null) {
    throw const _Refused('--degrade applies to --recipe only');
  }
  final text = textOf(path);
  final Score piece;
  try {
    piece = parseScore(text);
  } on FormatException catch (error) {
    throw _Refused('$path: ${error.message}');
  }
  return (
    signal: composeScore(piece),
    recipe: {'format': 'score', 'title': piece.title, 'text': piece.source},
    sampleRate: piece.sampleRate,
  );
}

void _render(_Piece piece, PythonPath path, String? manifest, StringSink out) {
  final (:signal, :recipe, :sampleRate) = piece;
  final entry = writeRecorded(
    path,
    signal,
    recipe: recipe,
    sampleRate: sampleRate,
  );
  if (manifest != null) {
    final file = PythonPath(manifest);
    writeManifest(file, readManifest(file)..[path.name] = entry);
  }
  final seconds = secondsOfSignal(signal, sampleRate: sampleRate);
  out.writeln('$path: ${pythonFixed(seconds, 2)} s, sha256 ${entry['sha256']}');
}

void _sounds(
  PythonPath folder,
  int sampleRate,
  List<String>? names,
  StringSink out,
) {
  final entries = renderSounds(folder, sampleRate: sampleRate, names: names);
  for (final name in names ?? sfxPresets.keys) {
    if (entries['$name.wav'] case {'seconds': final double seconds}) {
      final path = folder / '$name.wav';
      out.writeln(
        '$name.wav: ${pythonFixed(seconds, 2)} s  ${playCommand(path.text)}',
      );
    }
  }
  out.writeln('manifest: ${folder / manifestName}');
}

void _run(_Call call, StringSink out) {
  final (:verb, :values) = call;
  String? text(String name) => values[name] as String?;
  PythonPath path(String name) => PythonPath(text(name)!);
  switch (verb) {
    case 'list':
      for (final MapEntry(:key, :value) in demos.entries) {
        out.writeln('${key.padRight(12)} ${value.line}');
      }
    case 'explain':
      for (final name in demosFor(text('name')!)) {
        _tell(buildDemo(name), out);
      }
    case 'demo':
      _demos(text('name')!, path('--out'), out);
    case 'render':
      final degrade = values['--degrade'] as double?;
      final piece = values.containsKey('--score')
          ? _fromScore(path('--score'), degrade)
          : _fromRecipe(path('--recipe'), degrade);
      _render(piece, path('--out'), text('--manifest'), out);
    case 'sfx':
      _sounds(
        path('--out'),
        values['--sample-rate'] as int? ?? sfxSampleRate,
        (values['--only'] as List<Object>?)?.cast(),
        out,
      );
  }
}

/// Runs one command and returns the exit code: 1 for a failure, 2 for bad
/// arguments.
int runMusicTheory(List<String> arguments, {StringSink? out, StringSink? err}) {
  final words = out ?? stdout;
  final errors = err ?? stderr;
  try {
    _run(_read(arguments), words);
    return 0;
  } on HelpAsked {
    words.write(_help);
    return 0;
  } on UsageError catch (error) {
    errors
      ..write(_usage)
      ..writeln('error: ${error.message}');
    return 2;
  } on _Refused catch (error) {
    words.writeln('error: ${error.message}');
  } on FormatException catch (error) {
    errors.writeln('error: ${error.message}');
  } on IOException catch (error) {
    errors.writeln('error: $error');
  }
  return 1;
}
