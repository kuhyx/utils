"""Entry point: ``python -m flutter_web_drive``; it runs the compiled Dart twin when there is one."""

from dart_twin import hand_over

if __name__ == "__main__":
    hand_over("flutter_web_drive_dart", "flutter_web_drive")

from flutter_web_drive.cli import main

raise SystemExit(main())
