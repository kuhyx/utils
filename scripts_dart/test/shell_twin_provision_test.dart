@TestOn('linux')
@Timeout(Duration(minutes: 15))
library;

import 'package:test/test.dart';

import 'twin.dart';

void main() => twinTests({'provision_firebase_android'});
