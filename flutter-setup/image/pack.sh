#!/bin/bash
# Pack everything a Flutter check job needs into one file the runner can mount.
#   pack.sh <flutter version> <output.sqfs>
# The paths matter: compiled output holds them, so an image is packed where it gets mounted.
# It deletes ~/sdk/flutter-slim, ~/.pub-cache and ~/.dartServer: for a throwaway runner only.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true ]] || { echo "pack.sh deletes the Dart caches of this home; it only runs on GitHub" >&2; exit 1; }
version=$1 out=$2
here=$(cd "$(dirname "$0")" && pwd)
sdk=~/sdk/flutter-slim
export PUB_CACHE=~/.pub-cache
rm -rf "$sdk" "$PUB_CACHE" ~/.dartServer
git clone --quiet --depth 1 --branch "$version" https://github.com/flutter/flutter.git "$sdk"
export PATH="$sdk/bin:$PATH"
flutter --disable-analytics >/dev/null
flutter precache --web --linux --no-android --no-ios
dart=$(cut -d. -f1,2 <"$sdk/bin/cache/dart-sdk/version")

echo "== packages"
xargs -P 6 -L 1 bash -c 'dart pub cache add "$0" --version "$1" >/dev/null 2>&1 || echo "left out: $0 $1"' <"$here/packages.txt"

echo "== prepared test compiles"
seeds=$(mktemp -d)
grep -v '^#' "$here/seeds.txt" | while read -r -a pins; do
    [[ ${pins[0]} != newest ]] || pins=(material_ui any)
    app=$(mktemp -d)/seed
    mkdir -p "$app/test"
    {
        printf 'name: seed\npublish_to: none\nenvironment:\n  sdk: ^%s.0\n' "$dart"
        printf 'dependencies:\n  flutter:\n    sdk: flutter\n'
        printf '  %s: %s\n' "${pins[@]}"
        printf 'dev_dependencies:\n  flutter_test:\n    sdk: flutter\n'
    } >"$app/pubspec.yaml"
    {
        printf "import 'package:flutter/%s.dart';\n" foundation gestures rendering scheduler services widgets
        printf "import 'package:flutter_test/flutter_test.dart';\n"
        [[ ${pins[0]} != material_ui ]] || printf "import 'package:material_ui/material_ui.dart';\n"
        printf "void main() => testWidgets('starts', (tester) => tester.pumpWidget(const SizedBox()));\n"
    } >"$app/test/seed_test.dart"
    seed=$seeds/$(IFS=-; echo "${pins[*]}")
    mkdir "$seed"
    # A Flutter that needs other versions of these packages does without this one.
    if (cd "$app" && flutter pub get && flutter test -v --no-pub && { dart analyze test || true; }) </dev/null >"$app/log" 2>&1; then
        mv "$app"/build/test_cache/build/*.dill "$seed/test.dill"
        python3 "$here/describe_seed.py" "$app" "$app/log" "$seed"
        echo "prepared: ${pins[*]}"
    else
        rm -r "$seed"
        echo "left out: ${pins[*]}"
        tail -5 "$app/log"
    fi
done
# They differ in a few bytes only: one stays whole, of the others the difference (15 MB -> 0.5 MB each).
whole=("$seeds"/material_ui-any/test.dill)
[[ -f ${whole[0]} ]] || whole=("$seeds"/*/test.dill)
[[ -f ${whole[0]} ]]
mv "${whole[0]}" "$seeds/whole.dill"
for dill in "$seeds"/*/test.dill; do
    [[ ! -f $dill ]] || zstd -q -19 -T0 --long=31 --rm --patch-from="$seeds/whole.dill" "$dill" -o "${dill%.dill}.patch"
done

echo "== analysis cache"
app=$(mktemp -d)/warmup
cp -R "$here/warmup" "$app"
sed -i "s/^  sdk: ^.*/  sdk: ^$dart.0/" "$app/pubspec.yaml"
(
    cd "$app"
    flutter pub get >/dev/null || { sed -i -E 's/^(  [a-z_0-9]+): [0-9].*/\1: any/' pubspec.yaml && flutter pub get >/dev/null; }
    dart analyze lib | tail -3
) || echo "left out: the analysis cache"
mkdir -p ~/.dartServer

echo "== trim"
commit=$(git -C "$sdk" rev-parse HEAD)
git -C "$sdk" cat-file commit HEAD >/tmp/commit
engine=$(git -C "$sdk" ls-files --stage bin/internal/engine.version | cut -d' ' -f2)
rm -rf "$sdk/.git"
git -C "$sdk" init -q
[[ $(git -C "$sdk" hash-object -t commit -w --literally /tmp/commit) == "$commit" ]]
echo "$commit" >"$sdk/.git/HEAD"
echo "$commit" >"$sdk/.git/refs/tags/$version"
echo "$commit" >"$sdk/.git/shallow"
[[ -z $engine ]] || git -C "$sdk" update-index --add --cacheinfo "100644,$engine,bin/internal/engine.version"
# flutter build web --no-web-resources-cdn puts this font of the engine into the app.
font=engine/src/flutter/txt/third_party/fonts/Roboto-Regular.ttf
[[ ! -f $sdk/$font ]] || cp "$sdk/$font" /tmp/roboto.ttf
rm -rf "${sdk:?}"/.git/hooks "${sdk:?}"/{dev,examples,engine,docs} "$sdk"/packages/*/{test,example}
[[ ! -f /tmp/roboto.ttf ]] || install -Dm644 /tmp/roboto.ttf "$sdk/$font"
mkdir "$sdk"/{dev,examples} # flutter analyze of older versions lists both
rm -rf "$PUB_CACHE"/_temp "$PUB_CACHE"/hosted/pub.dev/.cache "$PUB_CACHE"/hosted/pub.dev/*/{example,test,doc}
cd "$sdk/bin/cache"
rm -rf downloads artifacts/engine/{android-*,linux-x64-profile,linux-x64-release} artifacts/gradle_wrapper pkg/*/test
# dart_runtime_service_vm stays: without it `dart test --coverage` waits forever.
rm -rf dart-sdk/bin/*_{tsan,msan,asan} dart-sdk/bin/resources/devtools \
    dart-sdk/bin/snapshots/{analysis_server,dartdevc,dart2bytecode,kernel_worker_aot}.dart.snapshot
du -sm "$sdk" "$PUB_CACHE" ~/.dartServer "$seeds"

echo "== image"
root=$(mktemp -d)
mv "$sdk" "$root/sdk"
mv "$PUB_CACHE" "$root/pub"
mv ~/.dartServer "$root/analysis"
mv "$seeds" "$root/seeds"
chmod 755 "$root" "$root/seeds"
mksquashfs "$root" "$out" -comp zstd -Xcompression-level 19 -b 256K -noappend -no-xattrs -quiet
ls -l "$out"
