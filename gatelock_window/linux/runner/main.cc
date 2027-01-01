#include <glib.h>

#include "my_application.h"
#include "no_wait.h"

int main(int argc, char** argv) {
  no_wait_begin(argv);
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
