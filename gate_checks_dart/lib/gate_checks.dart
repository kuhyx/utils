/// Four small commit checks. Each one takes the arguments of its script and
/// gives its exit code.
library;

export 'src/binaries.dart' show runNoBinaries;
export 'src/glob.dart' show shellGlob;
export 'src/override.dart' show runNoOverride;
export 'src/scope.dart' show runSubprojectScope;
export 'src/signin.dart' show runNoGmsSignin;
