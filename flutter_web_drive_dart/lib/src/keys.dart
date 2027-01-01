/// What Chromium wants to know about a key. A `text` makes it send the char
/// event that a Flutter text input listens for: Enter submits a field.
typedef Key = ({String key, String code, int virtual, String text});

Key _plain(String name, int virtual, [String text = '']) =>
    (key: name, code: name, virtual: virtual, text: text);

/// The keys that `key` can press, by name.
final Map<String, Key> keys = {
  'Enter': _plain('Enter', 13, '\r'),
  'Escape': _plain('Escape', 27),
  'Tab': _plain('Tab', 9),
  'Backspace': _plain('Backspace', 8),
  'Delete': _plain('Delete', 46),
  'Space': (key: ' ', code: 'Space', virtual: 32, text: ' '),
  'ArrowUp': _plain('ArrowUp', 38),
  'ArrowDown': _plain('ArrowDown', 40),
  'ArrowLeft': _plain('ArrowLeft', 37),
  'ArrowRight': _plain('ArrowRight', 39),
  'Home': _plain('Home', 36),
  'End': _plain('End', 35),
  'PageUp': _plain('PageUp', 33),
  'PageDown': _plain('PageDown', 34),
};
