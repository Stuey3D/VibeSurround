// VibeSurround Remover: takes VibeSurround and its sound card off this Mac. Run with administrator rights by the app's Uninstall, after macOS's own password box.
// It takes no paths from anybody: the card's place is fixed, and the app is the one this program sits in. Each must be a real folder with our own id inside, or it stays.
// It never restarts the sound service: the card leaves with the Mac's next restart.
#include <CoreFoundation/CoreFoundation.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
#ifndef ROOT          // the tests build it with a made-up one
#define ROOT ""
#endif
static int is(const char *p, CFStringRef id) { struct stat s; if (lstat(p, &s) || !S_ISDIR(s.st_mode)) return 0;
  CFURLRef u = CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)p, strlen(p), true); CFDictionaryRef d = u ? CFBundleCopyInfoDictionaryInDirectory(u) : NULL;
  CFTypeRef v = d ? CFDictionaryGetValue(d, kCFBundleIdentifierKey) : NULL; return v && CFGetTypeID(v) == CFStringGetTypeID() && CFEqual(v, id); }
static int run(char *const a[]) { char *e[] = {"PATH=/usr/bin:/bin:/usr/sbin:/sbin", NULL}; pid_t p; int r; if (posix_spawn(&p, a[0], NULL, NULL, a, e)) return 1; return waitpid(p, &r, 0) < 0 || r; }
static int gone(const char *p) { struct stat s; return lstat(p, &s) != 0; }
int main(void) { char raw[PATH_MAX], app[PATH_MAX]; uint32_t n = sizeof raw; const char *card = ROOT "/Library/Audio/Plug-Ins/HAL/SteerSurround.driver", *tail = "/VibeSurround.app";
  if (!*ROOT && (setgid(0) || setuid(0))) { puts("no rights"); return 1; }
  if (_NSGetExecutablePath(raw, &n) || !realpath(raw, app)) { puts("no app"); return 1; }
  for (int i = 0; i < 3; i++) { char *c = strrchr(app, '/'); if (!c) { puts("no app"); return 1; } *c = 0; }   // …/VibeSurround.app/Contents/MacOS/this
  size_t l = strlen(app), t = strlen(tail); if (l <= t || strcmp(app + l - t, tail) || !is(app, CFSTR("net.vibesdr.vibesurround"))) { puts("not our app"); return 1; }
  if (!gone(card)) { if (!is(card, CFSTR("net.vibesdr.steersurround"))) { puts("not our card"); return 1; } char *a[] = {"/bin/rm", "-rf", (char *)card, NULL}; run(a); if (!gone(card)) { puts("the card stayed"); return 1; } }
  char *b[] = {"/bin/rm", "-rf", app, NULL}; run(b); if (!gone(app)) { puts("the app stayed"); return 1; }
  if (!*ROOT) { char *k[] = {"net.vibesdr.vibesurround.app", "net.vibesdr.steersurround.pkg"}; for (int i = 0; i < 2; i++) { char *f[] = {"/usr/sbin/pkgutil", "--forget", k[i], NULL}; run(f); } }
  puts("removed"); return 0; }
