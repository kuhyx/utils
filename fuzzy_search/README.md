# `fuzzy_search` finds things in a list

You type some text. The code gives back the things that match it.
It finds them when you miss a key or swap two of them too.
It gives you at least one thing each time. Just a bare list gives none.

```dart
fuzzySearch(typed, cities, (city) => [city.name, city.region]);
fuzzyFilter(typed, files, (file) => [file.name]);
```

- `fuzzySearch` puts the best match first. Then it adds the close ones.
- `fuzzyFilter` keeps the list as you sort it. You use it for a list with sums.

`fuzzyFilter` shows a slip when no thing in the list has your exact words.
Case, marks and signs do not count, so `sliwka` finds `Śliwka`.
You can type the words in any way round.
`lib/src/cost.dart` holds the price of each slip.

## You add it to your `pubspec.yaml`

```yaml
dependencies:
  fuzzy_search:
    git:
      url: https://github.com/kuhyx/utils
      ref: fuzzy_search-v0.1.0
      path: fuzzy_search
```

## `ts_core` has the same code for the web

Both read the same tests in `test/cases.json`. You change the two at once.
`dart test` runs the tests here.
