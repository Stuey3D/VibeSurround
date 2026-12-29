// loads the card, locks itself into Apple's own rules for the sound service, then asks the card to take a client's memory. Installs nothing.
#include <CoreAudio/AudioServerPlugIn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <time.h>
int sandbox_init_with_parameters(const char*, uint64_t, const char*const[], char**);
static OSStatus pc(AudioServerPlugInHostRef h,AudioObjectID o,UInt32 n,const AudioObjectPropertyAddress*a){return 0;} static OSStatus cf(AudioServerPlugInHostRef h,CFStringRef k,CFPropertyListRef*d){*d=NULL;return 0;}
static OSStatus wf(AudioServerPlugInHostRef h,CFStringRef k,CFPropertyListRef d){return 0;} static OSStatus df(AudioServerPlugInHostRef h,CFStringRef k){return 0;} static OSStatus rq(AudioServerPlugInHostRef h,AudioObjectID o,UInt64 a,void*i){return 0;}
int main(int c,char**v){ static AudioServerPlugInHostInterface H={pc,cf,wf,df,rq}; AudioServerPlugInDriverRef d=NULL;
 CFURLRef u=CFURLCreateFromFileSystemRepresentation(0,(UInt8*)v[1],strlen(v[1]),true); CFPlugInRef p=CFPlugInCreate(0,u); CFArrayRef f=p?CFPlugInFindFactoriesForPlugInTypeInPlugIn(kAudioServerPlugInTypeUUID,p):NULL; if(!f||!CFArrayGetCount(f)){puts("no plugin");return 1;}
 IUnknownVTbl**k=CFPlugInInstanceCreate(0,CFArrayGetValueAtIndex(f,0),kAudioServerPlugInTypeUUID); (*k)->QueryInterface(k,CFUUIDGetUUIDBytes(kAudioServerPlugInDriverInterfaceUUID),(void**)&d); printf("init %d\n",(int)(*d)->Initialize(d,&H));
 if(strcmp(v[2],"none")){ FILE*q=fopen(v[2],"r"); char*s=calloc(1,1<<20); fread(s,1,(1<<20)-1,q); fclose(q); char*e=NULL; const char*pr[]={"TMPDIR","/private/var/tmp/none",NULL}; int r=sandbox_init_with_parameters(s,0,pr,&e); printf("sandbox rc %d %s\n",r,e?e:""); if(r)return 2; printf("can read /Applications app: %s\n",access("/Applications/VibeSurround.app/Contents/MacOS/VibeSurround",R_OK)?"no":"yes"); }
 int pid=atoi(v[3]); CFStringRef n=CFStringCreateWithCString(0,v[4],kCFStringEncodingUTF8); AudioObjectPropertyAddress a={'SShr',kAudioObjectPropertyScopeGlobal,0}; struct timespec t0,t1;
 for(int i=0;i<2;i++){ clock_gettime(CLOCK_MONOTONIC,&t0); OSStatus e=(*d)->SetPropertyData(d,3,pid,&a,0,NULL,8,&n); clock_gettime(CLOCK_MONOTONIC,&t1); printf("card says %s (%d) in %.1f ms\n",e?"REFUSED":"GIVEN",(int)e,(t1.tv_sec-t0.tv_sec)*1e3+(t1.tv_nsec-t0.tv_nsec)/1e6); }
 return 0; }
