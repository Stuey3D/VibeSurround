#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <stdio.h>
#include <unistd.h>
int main(int c,char**v){ umask(0); shm_unlink(v[1]); int f=shm_open(v[1],O_RDWR|O_CREAT|O_EXCL,0666); if(f<0||ftruncate(f,4096+16384*12*4+(1<<20))){perror("shm");return 1;} unsigned*m=mmap(0,4096,PROT_READ,MAP_SHARED,f,0); printf("%d\n",getpid()); fflush(stdout); sleep(12); fprintf(stderr,"client sees magic %x\n",m[0]); shm_unlink(v[1]); return 0; }
