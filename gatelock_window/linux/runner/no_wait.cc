#include "no_wait.h"

#include <X11/Xlib.h>
#include <X11/extensions/Xcomposite.h>
#include <gdk/gdkx.h>
#include <unistd.h>

static const char kSetting[] = "vblank_mode";

// Whether the setting is ours: one that the user gave stays.
static bool is_ours = false;

static char** arguments = nullptr;

void no_wait_begin(char** argv) {
  arguments = argv;
  if (g_getenv(kSetting) != nullptr) return;
  Display* display = XOpenDisplay(nullptr);
  if (display == nullptr) return;
  int event = 0;
  int error = 0;
  is_ours = XCompositeQueryExtension(display, &event, &error);
  XCloseDisplay(display);
  if (is_ours) g_setenv(kSetting, "0", TRUE);
}

void no_wait_finish(GtkWindow* window) {
  if (!is_ours) return;
  gtk_widget_realize(GTK_WIDGET(window));
  GdkWindow* surface = gtk_widget_get_window(GTK_WIDGET(window));
  GdkDisplay* display = gdk_window_get_display(surface);
  gdk_x11_display_error_trap_push(display);
  XCompositeRedirectWindow(GDK_DISPLAY_XDISPLAY(display),
                           GDK_WINDOW_XID(surface), CompositeRedirectAutomatic);
  if (gdk_x11_display_error_trap_pop(display) != 0) {
    // Never draw without waiting into a window that X may flip.
    g_warning("the window is not redirected: it waits for the monitor");
    g_setenv(kSetting, "2", TRUE);
    execv("/proc/self/exe", arguments);
  }
  g_autoptr(GdkGLContext) context =
      gdk_window_create_gl_context(surface, nullptr);
  if (context != nullptr && gdk_gl_context_realize(context, nullptr)) {
    gdk_gl_context_make_current(context);
    gdk_gl_context_clear_current();
  }
  g_unsetenv(kSetting);
}
