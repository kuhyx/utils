/// Fails when code builds a path under `~` that `~` may not contain.
library;

export 'src/check.dart'
    show Finding, allowMarker, runHomePaths, scanFile, scanText, walk;
