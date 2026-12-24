#!/bin/bash
# Run what our pipelines run against the mounted image, before any of them gets it.
#   test.sh <flutter version>
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "$(mktemp -d)"
step() {
    local start=$EPOCHREALTIME
    timeout -k 5 90 "${@:2}" >/tmp/step.log 2>&1 || { echo "FAILED: $1"; tail -40 /tmp/step.log; exit 1; }
    echo "$1: $(((${EPOCHREALTIME/./} - ${start/./}) / 1000)) ms"
}
took() { sed -n 's/.*Compiling .* took \([0-9]*\)ms.*/\1/p' /tmp/step.log | head -1; }

step "flutter --version" flutter --version
grep -q "Flutter $1 " /tmp/step.log
step "flutter create" flutter create --platforms=web,linux --project-name tried .
sed -i 's/^version:.*/version: 1.2.3+4/' pubspec.yaml
printf "import 'package:test/test.dart';\nvoid main() => test('adds', () => expect(1 + 1, 2));\n" >test/plain_test.dart
flutter pub add dev:test dev:coverage >/dev/null
step "dart format" dart format lib test
step "dart analyze" dart analyze
step "flutter analyze" flutter analyze
rm -rf build
step "first test, nothing prepared" flutter test -v
cold=$(took)
rm -rf build
python3 "$here/../seed.py" .
step "first test, prepared" flutter test -v --coverage
warm=$(took)
echo "compile: $cold ms -> $warm ms"
[[ $(find build/test_cache -name '*.dill' | wc -l) == 1 ]] || { echo "FAILED: the compiler looked for another name"; exit 1; }
((warm < cold * 7 / 10)) || { echo "FAILED: the prepared compile was not used"; exit 1; }
step "dart test" dart test --coverage=coverage test/plain_test.dart
step "dart run" dart run coverage:format_coverage --lcov -i coverage -o coverage/lcov.info
step "flutter build web" flutter build web --release
step "flutter build web, nothing from Google" flutter build web --release --no-web-resources-cdn
printf "void main() => print('runs');\n" >hello.dart
step "dart compile exe" dart compile exe hello.dart -o hello
[[ $(./hello) == runs ]]
git -C ~/sdk/flutter-slim rev-parse HEAD
