# This step sets up Flutter for CI

It takes two seconds.
It makes the first test run fast too.

```yaml
- uses: kuhyx/utils/flutter-setup@flutter-setup-v2
  with:
    flutter-version: 3.50.4
    working-directory: app
```

`flutter-version` takes the version from your `.fvmrc`.
`working-directory` takes the folder of your `pubspec.lock`.
You need no cache of your own.

## The step mounts one big file

Each Flutter version has one file.
The file holds Flutter, the packages of our apps, and a warm cache.
The step gets the file from GitHub and mounts it.
So it can skip the slow part.

`seed.py` gives your app the warm cache.
The cache must fit the versions in `pubspec.lock`.
If it does not fit, the first test takes ten more seconds.
Then you add your versions to `image/seeds.txt`.

Some versions of Flutter have no file.
Then the step takes 4 to 12 seconds, and the log tells you.

## A job makes the files

`flutter-images` makes each file and tests it.
Each day it packs the new Flutter, if we lack that one.
You start it by hand if you change `image/`:

```bash
gh workflow run flutter-images.yml -f versions="3.50.3 3.50.4"
```

## It can't build the app for Android

That build needs the Android files, and we left them out.
`subosito/flutter-action` has them.
