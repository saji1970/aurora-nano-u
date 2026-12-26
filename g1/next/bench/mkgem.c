#include <stdint.h>
#include <stdio.h>
struct layer { int once, dw, H, W, C, Ho, Wo, Co, k, s, pt, pl, zi, zo, lo, hi; const int8_t *w; const int32_t *b, *m; const int8_t *r; };
#include "net.h"
int main(void){ int n=sizeof net/sizeof*net; for(int i=0;i<n;i++){const struct layer*l=&net[i]; printf("static int8_t gw%d[] __attribute__((aligned(64)))={",i);
 if(l->dw) for(int c=0;c<l->C;c++)for(int p=0;p<l->k*l->k;p++)printf("%d,",l->w[p*l->C+c]);
 else for(int p=0;p<l->k*l->k;p++)for(int g=0;g<l->C;g++)for(int o=0;o<l->Co;o++)printf("%d,",l->w[(o*l->k*l->k+p)*l->C+g]);
 printf("};\n");}
 printf("static int8_t *const gw[]={");for(int i=0;i<n;i++)printf("gw%d,",i);printf("};\n");}
