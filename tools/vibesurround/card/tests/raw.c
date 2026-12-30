// Loads a card in this program only (nothing is installed), sets it to undecoded Dolby and back while sound plays, and checks that every byte arrives, in order, with its format.
// Sign it as net.vibesdr.vibesurround.cardtest with the hardened runtime and rt.entitlements, or the card refuses it. Usage: raw <SteerSurround.driver>
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CFPlugInCOM.h>
#include <CoreFoundation/CoreFoundation.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#define HEAD 4096
#define PCM (16384 * 12 * 4)
#define RAW (1 << 20)
static AudioServerPlugInDriverRef D;
static OSStatus pc(AudioServerPlugInHostRef h, AudioObjectID o, UInt32 n, const AudioObjectPropertyAddress *a) { return 0; }
static OSStatus cp(AudioServerPlugInHostRef h, CFStringRef k, CFPropertyListRef *o) { *o = NULL; return 0; }
static OSStatus wr(AudioServerPlugInHostRef h, CFStringRef k, CFPropertyListRef d) { return 0; }
static OSStatus dl(AudioServerPlugInHostRef h, CFStringRef k) { return 0; }
static OSStatus rq(AudioServerPlugInHostRef h, AudioObjectID o, UInt64 a, void *i) { return (*D)->PerformDeviceConfigurationChange(D, o, a, i); }
static AudioServerPlugInHostInterface H = {pc, cp, wr, dl, rq};
static AudioObjectID S = 7;
static void format(double rate, UInt32 id, UInt32 ch) { AudioObjectPropertyAddress p = {kAudioStreamPropertyPhysicalFormat, kAudioObjectPropertyScopeGlobal, 0}; AudioStreamBasicDescription f = {rate, id, 0, 0, 0, 0, ch, 0, 0}; (*D)->SetPropertyData(D, S, 0, &p, 0, 0, sizeof f, &f); usleep(80000); }
int main(int c, char **v) { CFURLRef l = CFURLCreateFromFileSystemRepresentation(0, (UInt8 *)v[1], strlen(v[1]), 1); CFBundleRef b = CFBundleCreate(0, l); if (!b || !CFBundleLoadExecutable(b)) { puts("no card"); return 1; }
  void *(*f)(CFAllocatorRef, CFUUIDRef) = CFBundleGetFunctionPointerForName(b, CFSTR("BlackHole_Create")); IUnknownVTbl **k = f(0, kAudioServerPlugInTypeUUID); (*k)->QueryInterface(k, CFUUIDGetUUIDBytes(kAudioServerPlugInDriverInterfaceUUID), (void **)&D); (*D)->Initialize(D, &H);
  char n[40]; snprintf(n, sizeof n, "/vsr.r%d", getpid()); int d = shm_open(n, O_RDWR | O_CREAT | O_EXCL, 0666); ftruncate(d, HEAD + PCM + RAW); char *m = mmap(0, HEAD + PCM + RAW, PROT_READ | PROT_WRITE, MAP_SHARED, d, 0);
  AudioObjectPropertyAddress a = {'SShr', kAudioObjectPropertyScopeGlobal, 0}; CFStringRef s = CFStringCreateWithCString(0, n, kCFStringEncodingUTF8); if ((*D)->SetPropertyData(D, 3, getpid(), &a, 0, 0, 8, &s)) { puts("BAD refused"); return 1; } shm_unlink(n);
  (*D)->StartIO(D, 3, 1); unsigned seed = 1; UInt64 seen = 0; long bad = 0, turns = 0; double when = 0; int kinds = 0;
  UInt32 id[] = {'cac3', 'cac3', 'ec-3', 'cec3', 'cc+3'}; double rate[] = {48000, 192000, 192000, 192000, 192000}; static UInt8 x[4096 * 4]; static float q[512 * 12];
  for (int r = 0; r < 40; r++) { int i = r % 5; format(rate[i], id[i], 2); UInt64 *end = (UInt64 *)(m + 56); UInt64 e0 = *end; if (e0 != seen) bad++;
    for (int t = 0; t < 200; t++) { UInt32 fr = 128 + rand_r(&seed) % 3900; for (UInt32 j = 0; j < fr * 4; j++) x[j] = rand_r(&seed) >> 7; AudioServerPlugInIOCycleInfo y; memset(&y, 0, sizeof y); y.mOutputTime.mSampleTime = when; when += fr;
      (*D)->DoIOOperation(D, 3, S, 1, kAudioServerPlugInIOOperationWriteMix, fr, &y, x, 0); turns++; if (*end != seen + fr * 4) bad++; for (UInt32 j = 0; j < fr * 4; j++) if ((UInt8)m[HEAD + PCM + (seen + j) % RAW] != x[j]) { bad++; break; } seen += fr * 4; }
    if (*(UInt32 *)(m + 68) == (UInt32)rate[i] && *(UInt32 *)(m + 64) != 0) kinds++;
    format(48000, 'lpcm', 12); SInt64 p0 = *(SInt64 *)(m + 48); for (int j = 0; j < 512 * 12; j++) q[j] = 0.25f; AudioServerPlugInIOCycleInfo y; memset(&y, 0, sizeof y); y.mOutputTime.mSampleTime = when; when += 512; (*D)->DoIOOperation(D, 3, S, 1, kAudioServerPlugInIOOperationWriteMix, 512, &y, q, 0); if (*end != seen || *(SInt64 *)(m + 48) == p0) bad++; }   // our own sound: into its own half, and only there
  (*D)->StopIO(D, 3, 1); printf("%s undecoded: %ld turns, %llu bytes, formats right %d of 40, wrong %ld\n", bad || kinds != 40 ? "BAD" : "ok", turns, seen, kinds, bad); return bad || kinds != 40; }
