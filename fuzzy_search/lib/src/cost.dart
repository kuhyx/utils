import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fuzzy_search/src/keys.dart';

// What each slip costs; a wrong letter is 100, an exact match 0.
const _missed = 60;
const _extra = 70;
const _swapped = 50;
const _near = 50;
const _wrong = 100;
const _doubled = 30;
const _space = 10;

// Where the match lies. A whole word with one slip goes before a stretch from
// inside a longer word: `mago` is Mango before it is Jagoda.
const _laterWord = 10;
const _unfinishedWord = 12;
const _insideWord = 65;

const _blank = 0x20;

/// The cheapest way to read [typed] as some part of [text]: a weighted edit
/// distance to its closest stretch. Both are folded.
int alignCost(String typed, String text) {
  final width = text.length + 1;
  var twoBack = Int32List(width);
  var last = Int32List(width);
  var row = Int32List(width);
  for (var j = 0; j < width; j++) {
    last[j] = _startCost(text, j);
  }
  var before = -1;
  for (var i = 0; i < typed.length; i++) {
    final letter = typed.codeUnitAt(i);
    final extra = _skipCost(letter, before, _extra);
    row[0] = last[0] + extra;
    var wantedBefore = -1;
    for (var j = 1; j < width; j++) {
      final wanted = text.codeUnitAt(j - 1);
      final int swap;
      if (letter == wanted) {
        swap = 0;
      } else {
        swap = isNear(letter, wanted) ? _near : _wrong;
      }
      var best = math.min(last[j - 1] + swap, last[j] + extra);
      best = math.min(
        best,
        row[j - 1] + _skipCost(wanted, wantedBefore, _missed),
      );
      if (swap != 0 && letter == wantedBefore && before == wanted) {
        best = math.min(best, twoBack[j - 2] + _swapped);
      }
      row[j] = best;
      wantedBefore = wanted;
    }
    before = letter;
    (twoBack, last, row) = (last, row, twoBack);
  }
  var best = last[0] + _endCost(text, 0);
  for (var j = 1; j < width; j++) {
    best = math.min(best, last[j] + _endCost(text, j));
  }
  return best;
}

/// What it costs that [letter], which follows [before], is only on one side.
int _skipCost(int letter, int before, int full) {
  if (letter == _blank) return _space;
  return letter == before ? _doubled : full;
}

/// What it costs to start the match at `text[start]`.
int _startCost(String text, int start) {
  if (start == 0) return 0;
  if (text.codeUnitAt(start - 1) == _blank) return _laterWord;
  // Only the first letter is missed.
  return start == 1 ? _missed : _insideWord;
}

/// What it costs to end the match before `text[end]`.
int _endCost(String text, int end) =>
    end == text.length || text.codeUnitAt(end) == _blank ? 0 : _unfinishedWord;
