#ifndef RUNNER_NO_WAIT_H_
#define RUNNER_NO_WAIT_H_

#include <gtk/gtk.h>

// Draws without waiting for the monitor, in two steps.
//
// GTK swaps the buffers on the thread that also runs Dart, and waits for the
// monitor there. X gives one tick a second while the monitors sleep, so the
// lock stood still for 1 to 2 s at a time.
//
// Not waiting alone is dangerous: X then flips a window that covers the whole
// screen at any moment, and the nouveau driver hangs on that (Xid 56,
// 2027-01-01: the session was lost). X copies a redirected window and never
// flips it, so a lock that does not wait must be redirected.

// Before GTK starts: Mesa reads the setting at the first use of the screen.
void no_wait_begin(char** argv);

// Before the Dart program starts: redirects the window, and takes the setting
// back so that no program the lock starts gets it.
void no_wait_finish(GtkWindow* window);

#endif  // RUNNER_NO_WAIT_H_
