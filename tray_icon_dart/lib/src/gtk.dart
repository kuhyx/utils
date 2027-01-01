/// The few calls of GTK 3 a tray icon needs.
///
/// `GtkStatusIcon` and not AppIndicator: an AppIndicator opens only a menu on
/// a left click, and i3bar takes a `GtkStatusIcon` with no helper.
library;

import 'dart:convert';
import 'dart:ffi';

/// A pointer to any GTK object.
typedef Ref = Pointer<Void>;

/// A C string.
typedef Text = Pointer<Uint8>;

/// The handler of a plain signal such as `activate`.
typedef Plain = Void Function(Ref, Ref);

/// The handler of `popup-menu`: icon, button, time, data.
typedef Popup = Void Function(Ref, UnsignedInt, UnsignedInt, Ref);

/// A function GTK's loop calls once, or again while it gives 1.
typedef Idle = Int Function(Ref);

/// GTK 3, GObject and GLib, opened on first use.
final class Gtk {
  /// Opens the libraries; throws an [ArgumentError] when GTK is missing.
  new() : _gtk = DynamicLibrary.open('libgtk-3.so.0');

  /// Its symbols include those of the libraries it is linked to.
  final DynamicLibrary _gtk;

  /// False when there is no screen.
  late final int Function(Ref, Ref) initCheck = _gtk
      .lookupFunction<Int Function(Ref, Ref), int Function(Ref, Ref)>(
        'gtk_init_check',
      );

  /// Runs the loop until [mainQuit].
  late final void Function() main = _gtk
      .lookupFunction<Void Function(), void Function()>('gtk_main');

  /// Ends [main].
  late final void Function() mainQuit = _gtk
      .lookupFunction<Void Function(), void Function()>('gtk_main_quit');

  /// A new, empty tray icon.
  late final Ref Function() newIcon = _gtk
      .lookupFunction<Ref Function(), Ref Function()>('gtk_status_icon_new');

  /// Shows an icon of the theme.
  late final void Function(Ref, Text) setIcon = _text(
    'gtk_status_icon_set_from_icon_name',
  );

  /// Sets the text at the pointer.
  late final void Function(Ref, Text) setTooltip = _text(
    'gtk_status_icon_set_tooltip_text',
  );

  /// Sets the name that screen readers say.
  late final void Function(Ref, Text) setTitle = _text(
    'gtk_status_icon_set_title',
  );

  /// Sets the name of the window, which is how the bar sorts its icons.
  late final void Function(Ref, Text) setName = _text(
    'gtk_status_icon_set_name',
  );

  /// Shows or hides the icon.
  late final void Function(Ref, int) setVisible = _gtk
      .lookupFunction<Void Function(Ref, Int), void Function(Ref, int)>(
        'gtk_status_icon_set_visible',
      );

  /// An empty menu.
  late final Ref Function() newMenu = _gtk
      .lookupFunction<Ref Function(), Ref Function()>('gtk_menu_new');

  /// A line of a menu.
  late final Ref Function(Text) newItem = _gtk
      .lookupFunction<Ref Function(Text), Ref Function(Text)>(
        'gtk_menu_item_new_with_label',
      );

  /// Adds a line to a menu.
  late final void Function(Ref, Ref) append = _gtk
      .lookupFunction<Void Function(Ref, Ref), void Function(Ref, Ref)>(
        'gtk_menu_shell_append',
      );

  /// Shows a widget and all in it.
  late final void Function(Ref) showAll = _gtk
      .lookupFunction<Void Function(Ref), void Function(Ref)>(
        'gtk_widget_show_all',
      );

  /// Frees a menu that was shown before.
  late final void Function(Ref) destroy = _gtk
      .lookupFunction<Void Function(Ref), void Function(Ref)>(
        'gtk_widget_destroy',
      );

  /// Opens a menu where the pointer is.
  late final void Function(Ref, Ref, Ref, Ref, Ref, int, int) popup = _gtk
      .lookupFunction<
        Void Function(Ref, Ref, Ref, Ref, Ref, UnsignedInt, UnsignedInt),
        void Function(Ref, Ref, Ref, Ref, Ref, int, int)
      >('gtk_menu_popup');

  /// Has the loop call a function; safe from every thread.
  late final int Function(Pointer<NativeFunction<Idle>>, Ref) idleAdd = _gtk
      .lookupFunction<
        UnsignedInt Function(Pointer<NativeFunction<Idle>>, Ref),
        int Function(Pointer<NativeFunction<Idle>>, Ref)
      >('g_idle_add');

  late final int Function(Ref, Text, Ref, Ref, Ref, int) _connect = _gtk
      .lookupFunction<
        UnsignedLong Function(Ref, Text, Ref, Ref, Ref, Int),
        int Function(Ref, Text, Ref, Ref, Ref, int)
      >('g_signal_connect_data');

  late final Ref Function(int) _alloc = _gtk
      .lookupFunction<Ref Function(Size), Ref Function(int)>('g_malloc');

  late final void Function(Ref) _free = _gtk
      .lookupFunction<Void Function(Ref), void Function(Ref)>('g_free');

  void Function(Ref, Text) _text(String name) => _gtk
      .lookupFunction<Void Function(Ref, Text), void Function(Ref, Text)>(name);

  /// Calls [handler] when [object] sends [signal].
  void connect(Ref object, String signal, Ref handler, [Ref? data]) => withText(
    signal,
    (text) => _connect(object, text, handler, data ?? nullptr, nullptr, 0),
  );

  /// A C copy of [text]; the one who reads it calls [take].
  Text give(String text) {
    final bytes = utf8.encode(text);
    final copy = _alloc(bytes.length + 1).cast<Uint8>();
    copy.asTypedList(bytes.length + 1)
      ..setAll(0, bytes)
      ..[bytes.length] = 0;
    return copy;
  }

  /// The text that [give] copied, which is freed.
  String take(Text text) {
    var length = 0;
    while (text[length] != 0) {
      length++;
    }
    final read = utf8.decode(text.asTypedList(length));
    _free(text.cast());
    return read;
  }

  /// Runs [use] with a C copy of [text].
  T withText<T>(String text, T Function(Text) use) {
    final copy = give(text);
    try {
      return use(copy);
    } finally {
      _free(copy.cast());
    }
  }
}
