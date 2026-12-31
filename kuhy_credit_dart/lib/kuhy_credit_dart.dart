/// The shared kuhy credit for terminal programs.
///
/// The words and the link come from `kuhy_credit/credit.json` through the
/// generator. The logo with its panel is the Flutter package `kuhy_credit`.
library;

import 'package:kuhy_credit_dart/src/credit_data.g.dart';

export 'package:kuhy_credit_dart/src/credit_data.g.dart'
    show creditText, creditUrl;

/// The one-line credit: the text, then the URL.
String creditLine() => '$creditText $creditUrl';
