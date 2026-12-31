/// Declared time-boxed holds: while one is active every gate stands down.
///
/// The Dart twin of the Python package `holds` (contract v1). Both read and
/// write the same file, so they can run side by side.
library;

export 'src/api.dart' show Holds;
export 'src/model.dart' show Hold, HoldsException;
