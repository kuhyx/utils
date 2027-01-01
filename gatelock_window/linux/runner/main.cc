#include <glib.h>

#include "my_application.h"

int main(int argc, char** argv) {
  // GTK swaps the buffers on the thread that also runs Dart, and waits for the
  // monitor there. X gives one tick a second while the monitors sleep, so the
  // lock stood still for 1 to 2 s at a time. Mesa reads this at the first
  // window.
  g_setenv("vblank_mode", "0", FALSE);
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
