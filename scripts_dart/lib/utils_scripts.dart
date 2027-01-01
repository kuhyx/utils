/// The scripts of this repo that hold logic.
///
/// Each one takes its arguments and gives an exit code.
library;

export 'src/deploy.dart' show runDeploy;
export 'src/firebase.dart' show runProvisionFirebaseAndroid;
export 'src/shell.dart' show Stop, orStop;
export 'src/subproject.dart' show runSubprojectTests;
export 'src/test_all.dart' show runTestAll;
export 'src/test_changed.dart' show runTestChanged;
export 'src/versions.dart' show compareVersions;
