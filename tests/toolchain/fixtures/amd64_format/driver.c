#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
extern int64_t Run(void) __asm__("formatprobe.Run");
static void check(FILE *file,const unsigned char *expected,size_t size) {
 unsigned char bytes[1024];
 if(fseek(file,0,SEEK_SET)!=0) abort();
 size_t count=fread(bytes,1,sizeof bytes,file);
 if(ferror(file) || count!=size || memcmp(bytes,expected,size)) {
  fprintf(stderr,"format output mismatch: got %zu bytes, expected %zu\n",count,size);
  if(count) fwrite(bytes,1,count,stderr);
  abort();
 }
}
int64_t NativeEntry(void) {
 FILE *out=tmpfile(),*err=tmpfile();
 int saved_out=dup(1),saved_err=dup(2);
 if(!out || !err || saved_out<0 || saved_err<0 || fflush(NULL)!=0 ||
    dup2(fileno(out),1)<0 || dup2(fileno(err),2)<0) abort();
 int64_t result=Run();
 if(fflush(NULL)!=0 || dup2(saved_out,1)<0 || dup2(saved_err,2)<0) abort();
 close(saved_out); close(saved_err);
 const unsigned char expected_out[]="literal %\nwidth=128 256\ni=-3 u=65535 f=1.25 b=true s=\xc2\xb5 e=bad\n"
  "[1, 2]\n[[1, 2], [3]]\n{\"a\": 1, \"b\": 2}\nowned value:7\nplain colour\nnul:\0:end\n\n";
 const unsigned char expected_err[]="stderr 17\n";
 check(out,expected_out,sizeof expected_out-1); check(err,expected_err,sizeof expected_err-1);
 if(fclose(out)!=0 || fclose(err)!=0 || result) abort();
 return 0;
}
