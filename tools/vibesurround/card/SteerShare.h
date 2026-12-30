//	STEER SURROUND 2.0/2.1 (Stuart 12-29): the card has NO INPUT, so nothing records and macOS shows no microphone. The sound is written into memory that VibeSurround made and
//	named for us, and ONLY a program signed by us may name one: without that check any program could listen to the Mac with no permission and no sign of it.
//	The same layout is read in tools/steer/Core.swift (CardFeed): change both or neither.
#include <stdatomic.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#define kSteer_PropertyShare 'SShr'
#define kShare_Magic 0x56537368u
#define kShare_Frames 16384u
#define kShare_Header 4096u
typedef struct { UInt32 magic, version, frames, channels; _Atomic UInt32 seq; _Atomic UInt32 epoch; Float32 gain; UInt32 pad; Float64 outSample; UInt64 outHost; _Atomic SInt64 end; _Atomic UInt64 rawEnd; UInt32 rawFormat, rawRate; } SteerShare;	// raw = the undecoded sound, bytes, behind the other
#define kShare_Bytes (kShare_Header + kShare_Frames * kNumber_Of_Channels * sizeof(Float32) + kRaw_Bytes)
#define kRaw_Bytes (1u << 20)
static SteerShare* _Atomic gShare = NULL;
static volatile SInt32 gShare_Pid = 0;

//	2.1: asked of the KERNEL, not of the Security framework: this runs inside macOS's sandbox for sound cards, which cannot look a program up or read its file, so 2.0's check turned
//	away our own app (found offline 12-29). The kernel holds what it verified as the program started: signed with a Developer ID, by which team, under which name, hardened, not being debugged.
int csops(pid_t inPid, unsigned int inOp, void* outData, size_t inSize);
static Boolean Share_Text(pid_t inPid, unsigned int inOp, char* outText, size_t inSize)
{
	char b[8 + 256]; memset(b, 0, sizeof b); if(csops(inPid, inOp, b, sizeof b - 1) != 0) return false;	// 8 bytes of header, then the text
	return strlcpy(outText, b + 8, inSize) < inSize;
}
static Boolean Share_Ours(pid_t inPid)
{
	UInt32 theFlags = 0, theKind = 0; char theTeam[64], theName[128]; const UInt32 kValid = 0x1, kRuntime = 0x10000, kDebugged = 0x10000000, kDeveloperID = 6;
	if(csops(inPid, 0, &theFlags, sizeof theFlags) != 0 || (theFlags & (kValid | kRuntime | kDebugged)) != (kValid | kRuntime)) return false;
	if(csops(inPid, 17, &theKind, sizeof theKind) != 0 || theKind != kDeveloperID) return false;
	if(!Share_Text(inPid, 14, theTeam, sizeof theTeam) || strcmp(theTeam, "6PV2X6THHM") != 0 || !Share_Text(inPid, 11, theName, sizeof theName)) return false;
	return strcmp(theName, "net.vibesdr.vibesurround") == 0 || strcmp(theName, "net.vibesdr.steer-test") == 0 || strcmp(theName, "net.vibesdr.vibesurround.cardtest") == 0;
}

//	from the property thread, never the sound's own
static OSStatus Share_Attach(CFStringRef inName, pid_t inPid)
{
	char theName[40]; if(!CFStringGetCString(inName, theName, sizeof theName, kCFStringEncodingUTF8)) return kAudioHardwareIllegalOperationError;
	SteerShare* theNew = NULL;
	if(theName[0] == 0) { if(gShare_Pid != inPid) return kAudioHardwareNoError; }
	else
	{
		if(strncmp(theName, "/vsr.", 5) != 0 || !Share_Ours(inPid)) { syslog(LOG_NOTICE, "VibeSurround card: process %d may not have the sound", (int)inPid); return kAudioHardwareIllegalOperationError; }
		int fd = shm_open(theName, O_RDWR); struct stat st; if(fd < 0) return kAudioHardwareUnspecifiedError;
		if(fstat(fd, &st) != 0 || st.st_size < (off_t)kShare_Bytes) { close(fd); return kAudioHardwareBadPropertySizeError; }
		void* p = mmap(NULL, kShare_Bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0); close(fd); if(p == MAP_FAILED) return kAudioHardwareUnspecifiedError;
		memset(p, 0, kShare_Bytes); theNew = p; theNew->version = 1; theNew->frames = kShare_Frames; theNew->channels = kNumber_Of_Channels; theNew->gain = 1; atomic_thread_fence(memory_order_release); theNew->magic = kShare_Magic;
	}
	gShare_Pid = theNew ? inPid : 0; SteerShare* theOld = atomic_exchange(&gShare, theNew);
	if(theOld) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{ munmap(theOld, kShare_Bytes); }); }	// the sound's thread is long past it by then
	return kAudioHardwareNoError;
}

//	the sound's own thread: no locks, no calls that can wait
static inline void Share_Write(Float64 inSample, UInt64 inHost, const Float32* inData, UInt32 inFrames, Float32 inGain)
{
	SteerShare* h = atomic_load_explicit(&gShare, memory_order_acquire); if(h == NULL || inFrames == 0 || inFrames > kShare_Frames / 2) return;
	Float32* d = (Float32*)((char*)h + kShare_Header); const UInt32 C = kNumber_Of_Channels, N = kShare_Frames; SInt64 s = (SInt64)inSample, e = atomic_load_explicit(&h->end, memory_order_relaxed);
	if(s < 0) return;
	if(s < e - (SInt64)(N / 2) || s > e + (SInt64)(N / 2)) { memset(d, 0, (size_t)N * C * sizeof(Float32)); atomic_fetch_add_explicit(&h->epoch, 1, memory_order_release); }	// the clock began again, or a long rest
	else for(SInt64 g = e; g < s; ++g) { memset(d + (g % N) * C, 0, C * sizeof(Float32)); }	// a short gap is silence, not old sound
	UInt32 a = (UInt32)(s % N), f = N - a < inFrames ? N - a : inFrames;
	memcpy(d + (size_t)a * C, inData, (size_t)f * C * sizeof(Float32)); if(f < inFrames) memcpy(d, inData + (size_t)f * C, (size_t)(inFrames - f) * C * sizeof(Float32));
	atomic_fetch_add_explicit(&h->seq, 1, memory_order_relaxed); atomic_thread_fence(memory_order_release); h->outSample = inSample; h->outHost = inHost; h->gain = inGain; atomic_thread_fence(memory_order_release); atomic_fetch_add_explicit(&h->seq, 1, memory_order_relaxed);
	atomic_store_explicit(&h->end, s + inFrames, memory_order_release);
}

//	what a player sends undecoded, as it is. Same rules: no locks, no waiting
static inline void Share_Raw(const void* inData, UInt32 inBytes, UInt32 inFormat, UInt32 inRate, Float32 inGain)
{
	SteerShare* h = atomic_load_explicit(&gShare, memory_order_acquire); if(h == NULL || inBytes == 0 || inBytes > kRaw_Bytes / 2) return;
	char* d = (char*)h + kShare_Header + (size_t)kShare_Frames * kNumber_Of_Channels * sizeof(Float32); UInt64 e = atomic_load_explicit(&h->rawEnd, memory_order_relaxed); UInt32 a = (UInt32)(e % kRaw_Bytes), f = kRaw_Bytes - a < inBytes ? kRaw_Bytes - a : inBytes;
	memcpy(d + a, inData, f); if(f < inBytes) memcpy(d, (const char*)inData + f, inBytes - f);
	h->rawFormat = inFormat; h->rawRate = inRate; h->gain = inGain; atomic_store_explicit(&h->rawEnd, e + inBytes, memory_order_release);
}
