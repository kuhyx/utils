/// `sorted(items, key=...)`: items with the same key keep their order, which
/// `List.sort` does not promise.
List<T> sortedByNumber<T>(Iterable<T> items, num Function(T) key) {
  final rows = items.indexed.toList()
    ..sort((a, b) {
      final order = key(a.$2).compareTo(key(b.$2));
      return order != 0 ? order : a.$1 - b.$1;
    });
  return [for (final (_, item) in rows) item];
}
