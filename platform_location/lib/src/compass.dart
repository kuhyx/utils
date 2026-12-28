import 'dart:math' as math;

const double _degree = math.pi / 180;

/// The way a phone points, in degrees clockwise from true north, 0 to 360.
///
/// [matrix] turns the phone's axes (x right, y up its screen, z out of it) into
/// east, north and up, row by row, as Android's `getRotationMatrixFromVector`
/// gives it. Its screen is drawn a quarter turn [turns] times, and magnetic
/// north is [declination] degrees east of true north.
///
/// Flat on a table that is where the top of the screen points, upright where
/// the back does. Both added up hold steady for all the ways between.
double headingOf(List<double> matrix, {int turns = 0, double declination = 0}) {
  // The axis that goes up the screen: y, x, -y, -x.
  final axis = turns.isEven ? 1 : 0;
  final sign = turns < 2 ? 1 : -1;
  final east = sign * matrix[axis] - matrix[2];
  final north = sign * matrix[3 + axis] - matrix[5];
  final degrees = math.atan2(east, north) / _degree + declination;
  // Twice: a hair below 0 is rounded up to 360 by the first.
  return degrees % 360 % 360;
}

/// The matrix of [headingOf] for the angles a browser gives, in degrees
/// (W3C Device Orientation).
List<double> rotationOf(double alpha, double beta, double gamma) {
  final (sa, ca) = (math.sin(alpha * _degree), math.cos(alpha * _degree));
  final (sb, cb) = (math.sin(beta * _degree), math.cos(beta * _degree));
  final (sg, cg) = (math.sin(gamma * _degree), math.cos(gamma * _degree));
  return [
    ca * cg - sa * sb * sg, -cb * sa, ca * sg + cg * sa * sb, //
    cg * sa + ca * sb * sg, ca * cb, sa * sg - ca * cg * sb, //
    -cb * sg, sb, cb * cg,
  ];
}
