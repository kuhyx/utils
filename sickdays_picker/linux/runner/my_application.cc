#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Opens the window empty, in the color of the page, before Flutter starts.
// Flutter draws its first frame 0.2 to 0.5 s later, into this same window.
static GdkRGBA show_empty(GtkWidget* window) {
  gboolean dark = FALSE;
  GSettingsSchemaSource* source = g_settings_schema_source_get_default();
  g_autoptr(GSettingsSchema) schema =
      source == nullptr ? nullptr
                        : g_settings_schema_source_lookup(
                              source, "org.gnome.desktop.interface", TRUE);
  if (schema != nullptr &&
      g_settings_schema_has_key(schema, "color-scheme")) {
    g_autoptr(GSettings) settings =
        g_settings_new("org.gnome.desktop.interface");
    g_autofree gchar* scheme = g_settings_get_string(settings, "color-scheme");
    dark = g_str_equal(scheme, "prefer-dark");
  }
  GdkRGBA color;
  gdk_rgba_parse(&color, dark ? "#211D1B" : "#F6F4F3");  // AppPalette
  gtk_widget_realize(window);
  // The X server paints this color itself; a GTK style would wait for the main
  // loop, which Flutter's start holds up.
  G_GNUC_BEGIN_IGNORE_DEPRECATIONS
  gdk_window_set_background_rgba(gtk_widget_get_window(window), &color);
  G_GNUC_END_IGNORE_DEPRECATIONS
  gtk_widget_show(window);
  gdk_display_flush(gtk_widget_get_display(window));
  return color;
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 760, 680);

  gtk_window_set_title(window, "Sick days");
  gtk_window_set_icon_name(window, "face-sick");

  GdkRGBA background_color = show_empty(GTK_WIDGET(window));

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Flutter starts to draw once the view is realized.
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // The window class, as sickdays.desktop and the window manager know it.
  g_set_prgname("sickdays");

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
