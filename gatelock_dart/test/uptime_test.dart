import 'package:gatelock/gatelock.dart';
import 'package:test/test.dart';

void main() {
  test('seconds are rounded as Python does, a half to the even one', () {
    for (final (ms, text) in [
      (0, '0'),
      (499, '0'),
      (500, '0'),
      (501, '1'),
      (1500, '2'),
      (2500, '2'),
      (21600000, '21600'),
    ]) {
      expect(secondsText(Duration(milliseconds: ms)), text, reason: '$ms');
    }
  });

  test('the clock goes forward', () {
    final before = elapsedSoFar();
    expect(elapsedSoFar(), greaterThanOrEqualTo(before));
  });

  test('a password prompt is known by its class, a monitor by its place', () {
    expect(isPrompt(['Gcr-prompter']), isTrue);
    expect(isPrompt(['pinentry-gtk-2', 'x']), isTrue);
    expect(isPrompt(['my-pinentry', 'kitty']), isFalse);
    const area = (left: 3840, top: 0, width: 2560, height: 1440);
    expect(
      monitorText((name: 'HDMI-0', area: area, primary: false)),
      'HDMI-0 2560x1440+3840+0',
    );
  });
}
