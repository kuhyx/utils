/// The programs that stand in for the real ones.
library;

/// Notes the call and, by chance, fails: the same call ends the same way.
const String stub = r'''
#!/bin/bash
name="$(basename "$0")"
if [[ "$name" == python3 && "$1" == -c ]]; then exec /usr/bin/python3 "$@"; fi
echo "$name $* | $PWD | ${PYTHONPATH:-} ${CHROME_EXECUTABLE:-}" >>"$LOG"
echo "out of $name"
echo "err of $name" >&2
if [[ "$name" == xvfb-run ]]; then shift 3; exec "$@"; fi
sum="$(cksum <<<"$* $SALT")"
((${sum%% *} % 5)) || exit 3
''';

/// Firebase with its state in a folder: a file per app, with its id and the
/// fingerprints that it has.
const String firebase = r'''
#!/bin/bash
echo "firebase $*" >>"$LOG"
cd "$STATE"
case "$1" in
    login:list) cat login ;;
    apps:list)
        [[ ! -e broken ]] || { echo '{"status":"error"}'; exit 1; }
        [[ ! -e odd ]] || { echo 'not json'; exit 0; }
        sep=""
        echo '{"status": "success", "result": ['
        for app in *.app; do
            [[ -e "$app" ]] || continue
            echo "$sep{\"packageName\": \"${app%.app}\", \"appId\": \"$(head -n 1 "$app")\"}"
            sep=,
        done
        echo ']}' ;;
    apps:create)
        echo "made $3"
        [[ ! -e full ]] || exit 4
        echo "1:$3" >"$5.app" ;;
    apps:android:sha:list)
        echo '{"result": ['
        cat -- $(grep -lx -- "$2" *.app)
        echo ']}' ;;
    apps:android:sha:create)
        echo "sha"
        [[ ! -e nosha ]] || exit 5
        echo "$3" | tr -d : | tr A-Z a-z >>"$(grep -lx -- "$2" *.app)" ;;
esac
''';
