/// The X server, as the lock's window needs it: which monitors are on, one
/// window over all of them, and the keyboard and the mouse.
library;

/// A place on the screen, in pixels.
typedef Area = ({int left, int top, int width, int height});

/// A monitor that shows a picture.
typedef Monitor = ({String name, Area area, bool primary});

/// [monitor] for the log, as `xrandr` writes it.
String monitorText(Monitor monitor) {
  final (:left, :top, :width, :height) = monitor.area;
  return '${monitor.name} ${width}x$height+$left+$top';
}

/// What the lock asks of the X server.
abstract interface class XScreen {
  /// The monitors that show a picture; null when X did not say, which is not
  /// the same as none.
  List<Monitor>? monitors();

  /// Puts the window over the whole screen, and above every other window when
  /// [raise].
  void cover({required bool raise});

  /// Puts the window above every other window.
  void raise();

  /// Takes the keyboard and the mouse. False while another program has them.
  bool grab();

  /// Gives the keyboard and the mouse back.
  void ungrab();

  /// Has the keys sent to the window, without keeping them from others.
  void focus();

  /// Puts every password prompt of the system above all other windows. Their
  /// names; none when X refused anything, so that the lock stays in front.
  List<String> raisePrompts();

  /// Shows the window on [area] only, above every other window and without the
  /// keyboard: a strip that shows while the user works elsewhere.
  void corner(Area area);

  /// Takes the window off the screen.
  void hide();
}

/// Programs that ask for a password, by the class of their window.
final _promptClass = RegExp(
  '^(gcr-prompter|pinentry.*|polkit-gnome-authentication-agent-1|lxpolkit|'
  r'ssh-askpass.*|x11-ssh-askpass|ksshaskpass|gnome-ssh-askpass)$',
  caseSensitive: false,
);

/// Whether a window with one of [names] as its class asks for a password.
bool isPrompt(Iterable<String> names) => names.any(_promptClass.hasMatch);
