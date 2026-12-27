#include "grapsee_webm.h"
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
int main(int argc,char **argv){
    if(argc!=2)return 1;
    char error[256]={0};const int w=64,h=48;
    GrapseeWebM *enc=grapsee_webm_open(argv[1],w,h,24,500,160,0x203040,error,sizeof error);
    if(!enc){fprintf(stderr,"%s\n",error);return 2;}
    uint32_t p[64*48];const int pts[]={0,40,110},dur[]={40,70,50};
    const uint32_t colors[]={0xffe02020,0xff20e020,0xff2020e0};
    for(int i=0;i<3;++i){for(int y=0;y<h;++y)for(int x=0;x<w;++x)p[y*w+x]=(x>=8+i*6&&x<48+i*3&&y>=8&&y<40)?colors[i]:0x00000000;
       if(!grapsee_webm_frame(enc,p,w*h,pts[i],dur[i])){fprintf(stderr,"%s\n",grapsee_webm_error(enc));grapsee_webm_close(enc);return 3;}}
    if(!grapsee_webm_finish(enc)){fprintf(stderr,"%s\n",grapsee_webm_error(enc));grapsee_webm_close(enc);return 4;}
    grapsee_webm_close(enc);return 0;
}
