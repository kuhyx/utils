/// One line of the menu a right click opens.
final class TrayItem {
  /// A line that reads [label] and answers a click with [id].
  const new(this.id, this.label);

  /// The line in the form [toJson] gives.
  new fromJson(Map<String, Object?> json)
    : id = json['id']! as String,
      label = json['label']! as String;

  /// What `TrayIcon.picks` says when the line is clicked.
  final String id;

  /// What the line shows.
  final String label;

  /// The line as it goes to the thread of GTK.
  Map<String, Object?> toJson() => {'id': id, 'label': label};
}

/// All that the tray shows at one moment.
final class TrayLook {
  /// A look with the theme icon [icon].
  const new({required this.icon, required this.tooltip, this.menu = const []});

  /// The look in the form [toJson] gives.
  new fromJson(Map<String, Object?> json)
    : icon = json['icon']! as String,
      tooltip = json['tooltip']! as String,
      menu = [
        for (final item in json['menu']! as List<Object?>)
          TrayItem.fromJson(item! as Map<String, Object?>),
      ];

  /// The name of an icon in the icon theme, such as `user-available`.
  final String icon;

  /// The text at the pointer.
  final String tooltip;

  /// The lines of the right click.
  final List<TrayItem> menu;

  /// The look as it goes to the thread of GTK.
  Map<String, Object?> toJson() => {
    'icon': icon,
    'tooltip': tooltip,
    'menu': [for (final item in menu) item.toJson()],
  };
}
