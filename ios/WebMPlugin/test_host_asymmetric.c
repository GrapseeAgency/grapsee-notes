#include "grapsee_webm.h"
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <unistd.h>
int main(int argc,char**argv){if(argc!=3)return 1;char e[256]={0};GrapseeWebM *bad=grapsee_webm_open(argv[2],2560,1600,24,2000,280,0x203040,e,sizeof e);if(bad||access(argv[2],F_OK)==0)return 2;const int w=1024,h=640;GrapseeWebM*g=grapsee_webm_open(argv[1],w,h,24,2500,280,0x203040,e,sizeof e);if(!g){puts(e);return 3;}uint32_t*p=malloc((size_t)w*h*4);if(!p)return 4;for(int f=0;f<2;f++){for(int y=0;y<h;y++)for(int x=0;x<w;x++)p[y*w+x]=(x>80+f*400&&x<350+f*400&&y>100&&y<500)?(f==0?0xffe02020:0xff20e020):0; if(!grapsee_webm_frame(g,p,(size_t)w*h,f==0?0:100,f==0?100:180)){puts(grapsee_webm_error(g));return 5;}}free(p);if(!grapsee_webm_finish(g)){puts(grapsee_webm_error(g));return 6;}grapsee_webm_close(g);return 0;}
