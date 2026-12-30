// Loads a card in this program only (nothing is installed): asks it for every property, then connects and disconnects while sound is playing.
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CoreFoundation.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

static OSStatus pc(AudioServerPlugInHostRef h, AudioObjectID o, UInt32 n, const AudioObjectPropertyAddress* a) { return 0; }
static OSStatus cf(AudioServerPlugInHostRef h, CFStringRef k, CFPropertyListRef* v) { *v = NULL; return 0; }
static OSStatus wf(AudioServerPlugInHostRef h, CFStringRef k, CFPropertyListRef v) { return 0; }
static OSStatus df(AudioServerPlugInHostRef h, CFStringRef k) { return 0; }
static OSStatus rq(AudioServerPlugInHostRef h, AudioObjectID o, UInt64 a, void* i) { return 0; }
static AudioServerPlugInHostInterface H = { pc, cf, wf, df, rq };
static AudioServerPlugInDriverRef d;
static _Atomic int run = 1;
static _Atomic long turns = 0;
static double worst = 0;
static AudioObjectID outStream;

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e3 + t.tv_nsec / 1e6; }

static int openCard(const char* p) {
  CFURLRef u = CFURLCreateFromFileSystemRepresentation(0, (const UInt8*)p, strlen(p), true);
  CFPlugInRef q = CFPlugInCreate(0, u);
  CFArrayRef f = q ? CFPlugInFindFactoriesForPlugInTypeInPlugIn(kAudioServerPlugInTypeUUID, q) : NULL;
  if (!f || !CFArrayGetCount(f)) return 1;
  IUnknownVTbl** k = CFPlugInInstanceCreate(0, CFArrayGetValueAtIndex(f, 0), kAudioServerPlugInTypeUUID);
  (*k)->QueryInterface(k, CFUUIDGetUUIDBytes(kAudioServerPlugInDriverInterfaceUUID), (void**)&d);
  return (*d)->Initialize(d, &H);
}

static void* sound(void* unused) {
  static float x[512 * 12];
  double s = 0;
  for (int i = 0; i < 512 * 12; i++) x[i] = i;
  while (run) {
    AudioServerPlugInIOCycleInfo c;
    memset(&c, 0, sizeof c);
    if (turns % 4000 == 3999) s += turns % 3 ? 300 : 100000;  // now and then a gap, short or long
    c.mOutputTime.mSampleTime = s;
    c.mOutputTime.mHostTime = 1000 + (UInt64)s;
    double a = now();
    (*d)->DoIOOperation(d, 3, outStream, 1, kAudioServerPlugInIOOperationWriteMix, 512, &c, x, NULL);
    a = now() - a;
    if (a > worst) worst = a;
    s += 512; turns++;
    usleep(100);
  }
  return NULL;
}

int main(int argc, char** argv) {
  if (openCard(argv[1])) { puts("did not load"); return 1; }
  static const UInt32 scopes[] = { kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyScopeInput, kAudioObjectPropertyScopeOutput };
  static const UInt32 sel[] = {
    'bcls','clas','stdv','lnam','lmak','ownd','bxl#','box#','dev#','uidd','rsrc','cust','uid ','muid','tran','akin','clkd','livn','goin','dflt','sflt','ltnc',
    'stm#','ctrl','saft','nsrt','nsr#','icon','hidn','ring','dch2','srnd','sfmt','sfma','pft ','pfta','sact','sdir','term','schn','SLat','SWhl','SShr',
    'lcsc','lcel','lcsv','lcdv','lcdr','lcdb','lcdc','bcvl','noSu' };
  long asked = 0, answered = 0, wrong = 0;
  for (AudioObjectID o = 1; o <= 16; o++) for (int s = 0; s < 3; s++) for (size_t p = 0; p < sizeof sel / 4; p++) {
    AudioObjectPropertyAddress a = { sel[p], scopes[s], 0 };
    Boolean st = 0; UInt32 n = 0, m = 0;
    asked++;
    if (!(*d)->HasProperty(d, o, 0, &a)) continue;
    (*d)->IsPropertySettable(d, o, 0, &a, &st);
    if ((*d)->GetPropertyDataSize(d, o, 0, &a, 0, NULL, &n)) continue;
    unsigned char* b = malloc(n + 64);
    memset(b, 0x5a, n + 64);
    OSStatus e = (*d)->GetPropertyData(d, o, 0, &a, 0, NULL, n, &m, b);
    for (int g = 0; g < 64; g++) if (b[n + g] != 0x5a) { wrong++; printf("object %u property %08x wrote past its end\n", o, sel[p]); break; }
    if (!e && m > n) { wrong++; printf("object %u property %08x: said %u, gave %u\n", o, sel[p], n, m); }
    if (!e) answered++;
    free(b);
  }
  AudioObjectPropertyAddress a = { kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput, 0 };
  AudioObjectID l[4] = { 0 }; UInt32 ni = 0, no = 0;
  (*d)->GetPropertyDataSize(d, 3, 0, &a, 0, NULL, &ni);
  a.mScope = kAudioObjectPropertyScopeOutput;
  (*d)->GetPropertyData(d, 3, 0, &a, 0, NULL, sizeof l, &no, l);
  outStream = l[0];
  printf("properties: asked %ld, answered %ld, wrong %ld; inputs %u, outputs %u\n", asked, answered, wrong, ni / 4, no / 4);
  a.mSelector = 'SShr'; a.mScope = kAudioObjectPropertyScopeGlobal;
  if (!(*d)->HasProperty(d, 3, 0, &a)) { puts("older card: nothing to connect to"); return 0; }
  (*d)->StartIO(d, 3, 1);
  pthread_t t; pthread_create(&t, 0, sound, 0);
  double t0 = now(); long n = 0, refused = 0;
  while (now() - t0 < 20000) {
    char name[40]; snprintf(name, sizeof name, "/vsr.s%d.%ld", getpid(), n);
    int f = shm_open(name, O_RDWR | O_CREAT | O_EXCL, 0666);
    ftruncate(f, 4096 + 16384 * 12 * 4 + (1 << 20));
    CFStringRef s = CFStringCreateWithCString(0, name, kCFStringEncodingUTF8);
    if ((*d)->SetPropertyData(d, 3, getpid(), &a, 0, NULL, 8, &s)) refused++;
    CFRelease(s); close(f); shm_unlink(name);
    if (n % 5 == 0) { CFStringRef none = CFSTR(""); (*d)->SetPropertyData(d, 3, getpid(), &a, 0, NULL, 8, &none); }
    n++; usleep(4000);
  }
  run = 0; pthread_join(t, 0);
  (*d)->StopIO(d, 3, 1);
  printf("connected %ld times during %ld turns of sound, refused %ld, slowest turn %.2f ms (a turn has 10.7)\n", n, turns, refused, worst);
  return 0;
}
