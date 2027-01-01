import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/site_app.dart';
import 'package:site_app/src/files.dart';

/// Where everything is for one run.
class Place {
  /// The places that [environment] names; `SITE_APP_UTILS` is the checkout of
  /// utils that the program came from.
  Place(this.environment);

  /// The environment of the program.
  final Map<String, String> environment;

  String _need(String name) =>
      environment[name] ?? (throw Refused('$name is not set'));

  /// The home folder.
  late final PythonPath home = PythonPath(_need('HOME'));

  /// The checkout of utils.
  late final PythonPath utils = PythonPath(_need('SITE_APP_UTILS'));

  /// The folder with the sandbox and the parts of the Android app.
  late final PythonPath parts = utils / 'site_app';

  /// The folder that the site serves as `/apps/`.
  late final PythonPath live = PythonPath(
    environment['SITE_APPS_DIR'] ??
        '${home.text}/services/personal-website-serve/apps',
  );

  /// The address of that folder.
  late final String url =
      environment['SITE_APPS_URL'] ?? 'https://kuhy.duckdns.org/apps';

  /// The files that all apps share.
  late final PythonPath shared = live / 'shared';

  /// What is kept between two runs.
  late final PythonPath cache = home / '.cache/site-apps';

  /// The lock file [name], which all sessions share.
  String lock(String name) => (live / '.$name.lock').text;
}

/// The output folder of [app] in [repo].
PythonPath distOf(PythonPath repo, SiteApp app) => repo / app.dist;
