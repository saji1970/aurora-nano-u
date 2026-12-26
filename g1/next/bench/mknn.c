/* host: runs layers 0-6, writes the input and output checksum of layers 7-12 */
#include <stdint.h>
#include <stdio.h>
struct layer { int once, dw, H, W, C, Ho, Wo, Co, k, s, pt, pl, zi, zo, lo, hi; const int8_t *w; const int32_t *b, *m; const int8_t *r; };
#include "net.h"
#include "nnkern.inc"
static int8_t buf[2][128*1024];
int main(void){ const int8_t*in=picture; for(int i=0;i<13;i++){ if(i==7){printf("static const int8_t nnin[]={");for(int j=0;j<net[7].H*net[7].W*net[7].C;j++)printf("%d,",in[j]);printf("};\n");} run(&net[i],in,buf[i&1]); in=buf[i&1]; }
 uint32_t h=0; for(int j=0;j<net[12].Ho*net[12].Wo*net[12].Co;j++) h=h*31+(uint8_t)in[j]; printf("#define NNSUM %uu\n",h); return 0;}
