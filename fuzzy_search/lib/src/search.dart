import 'dart:math' as math;

import 'package:fuzzy_search/src/cost.dart';
import 'package:fuzzy_search/src/fold.dart';

const _otherWordOrder = 30;

/// The cost per typed letter up to which an item counts as a match.
const _limit = 25;

/// The [items] that match [typed], the best first, slips of the finger
/// included. [textsOf] gives the texts of an item to look in.
///
/// Never empty unless [items] is: with no real match it holds the closest item.
/// With nothing typed it holds every item, in the order of the list.
List<T> fuzzySearch<T>(
  String typed,
  Iterable<T> items,
  Iterable<String?> Function(T item) textsOf,
) {
  final query = _Query(typed);
  if (query.isBlank) return [...items];
  final found =
      [
        for (final (index, item) in items.indexed)
          _Hit(index, item, query, textsOf(item)),
      ]..sort((a, b) {
        final byCost = a.cost.compareTo(b.cost);
        return byCost != 0 ? byCost : a.index.compareTo(b.index);
      });
  return [
    for (final (place, hit) in found.indexed)
      if (place == 0 || hit.isExact || hit.cost < query.limit) hit.item,
  ];
}

/// The [items] that match [typed], in the order of the list: for lists the
/// user sorts, or whose sums are shown.
///
/// Slips of the finger count only when no item holds the words as typed. Never
/// empty unless [items] is: with no real match it holds the closest item.
List<T> fuzzyFilter<T>(
  String typed,
  Iterable<T> items,
  Iterable<String?> Function(T item) textsOf,
) {
  final query = _Query(typed);
  if (query.isBlank) return [...items];
  final exact = [
    for (final item in items)
      if (query.isIn(textsOf(item).nonNulls)) item,
  ];
  if (exact.isNotEmpty || items.isEmpty) return exact;
  final hits = [
    for (final (index, item) in items.indexed)
      _Hit(index, item, query, textsOf(item)),
  ];
  final close = [
    for (final hit in hits)
      if (hit.cost < query.limit) hit.item,
  ];
  if (close.isNotEmpty) return close;
  return [hits.reduce((a, b) => b.cost < a.cost ? b : a).item];
}

class _Query {
  _Query(String typed) : raw = typed.trim().toLowerCase(), text = fold(typed);

  final String raw;
  final String text;
  late final List<String> words = text.split(' ');

  bool get isBlank => raw.isEmpty;
  int get limit => _limit * text.length;

  /// Whether [texts] hold what was typed: as it is, or each of its words.
  bool isIn(Iterable<String> texts) {
    if (texts.any((text) => text.toLowerCase().contains(raw))) return true;
    if (text.isEmpty) return false;
    final folded = [for (final text in texts) fold(text)];
    return words.every((word) => folded.any((text) => text.contains(word)));
  }

  /// How far [texts] are from what was typed.
  int costIn(Iterable<String> texts) {
    // Nothing but signs was typed, so there are no letters to compare.
    if (text.isEmpty) return 0;
    final folded = [for (final text in texts) fold(text)];
    if (folded.isEmpty) folded.add('');
    int closest(String part) =>
        [for (final text in folded) alignCost(part, text)].reduce(math.min);
    final inOrder = closest(text);
    if (words.length == 1) return inOrder;
    final anyOrder = [for (final word in words) closest(word)];
    return math.min(
      inOrder,
      anyOrder.reduce((a, b) => a + b) + _otherWordOrder,
    );
  }
}

class _Hit<T> {
  _Hit(this.index, this.item, _Query query, Iterable<String?> texts)
    : cost = query.costIn(texts.nonNulls),
      isExact = query.isIn(texts.nonNulls);

  final int index;
  final T item;
  final int cost;
  final bool isExact;
}
