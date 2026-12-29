#include <Security/Security.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>
#include <arpa/inet.h>
int csops(pid_t,unsigned,void*,size_t); int sandbox_init_with_parameters(const char*,uint64_t,const char*const[],char**);
static void str(int pid,unsigned op,const char*n){ char b[1024]={0}; int r=csops(pid,op,b,sizeof b); printf("  %s: %s (rc %d errno %d)\n",n,r?"-":b+8,r,r?errno:0); }
int main(int c,char**v){ int pid=atoi(v[1]); if(strcmp(v[2],"none")){ FILE*q=fopen(v[2],"r"); char*s=calloc(1,1<<20); fread(s,1,(1<<20)-1,q); fclose(q); char*e=NULL; const char*pr[]={"TMPDIR","/private/var/tmp/none",NULL}; printf("  sandbox rc %d\n",sandbox_init_with_parameters(s,0,pr,&e)); }
 SecCodeRef code=NULL; CFNumberRef n=CFNumberCreate(0,kCFNumberSInt32Type,&pid); const void*k[]={kSecGuestAttributePid},*x[]={n}; CFDictionaryRef d=CFDictionaryCreate(0,k,x,1,&kCFTypeDictionaryKeyCallBacks,&kCFTypeDictionaryValueCallBacks);
 OSStatus a=SecCodeCopyGuestWithAttributes(NULL,d,0,&code); printf("  find program %d, check it %d\n",(int)a,a?-1:(int)SecCodeCheckValidity(code,0,NULL));
 unsigned st=0,cat=0; int r=csops(pid,0,&st,4); printf("  kernel flags %08x (rc %d) valid %d adhoc %d runtime %d debugged %d\n",st,r,st&1,!!(st&2),!!(st&0x10000),!!(st&0x10000000)); r=csops(pid,17,&cat,4); printf("  kernel category %u (rc %d errno %d)\n",cat,r,r?errno:0); str(pid,14,"team"); str(pid,11,"identifier"); return 0; }
