#define _POSIX_C_SOURCE 200809L
#include "grapsee_webm.h"
#include <vpx/vpx_encoder.h>
#include <vpx/vp8cx.h>
#include <vpx/vpx_image.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>

#define MAX_BYTES (128ULL*1024*1024)
#define MAX_FRAMES 7200
typedef struct Buf { uint8_t bytes[512]; size_t n; int ok; } Buf;
typedef struct Cue {uint64_t pts,position;} Cue;
struct GrapseeWebM {
    FILE *f; vpx_codec_ctx_t codec; vpx_image_t image; int ready,allocated,finished,failed,width,height,total,frames,last_pts,last_duration;
    uint32_t matte; uint64_t written,segment_start; Cue cues[MAX_FRAMES]; size_t cue_count;
    char error[256];
};
static void report(GrapseeWebM *g,const char *msg){if(!g)return;g->failed=1;snprintf(g->error,sizeof g->error,"%s",msg);}
static void copy_error(char *dst,size_t n,const char *s){if(dst&&n)snprintf(dst,n,"%s",s);}
static int out(GrapseeWebM *g,const void *data,size_t size){
    if(g->failed||!g->f||size>MAX_BYTES-g->written){report(g,"WebM exceeds bounded file size.");return 0;}
    if(size&&fwrite(data,1,size,g->f)!=size){report(g,"Could not write WebM bytes.");return 0;}
    g->written+=size;return 1;
}
static unsigned id_len(uint32_t v){return v>0xffffffU?4:v>0xffffU?3:v>0xffU?2:1;}
static unsigned uint_len(uint64_t v){unsigned n=1;while(n<8&&v>(((uint64_t)1<<(8*n))-1))++n;return n;}
static unsigned vint_len(uint64_t v){unsigned n=1;while(n<8&&v>=(((uint64_t)1<<(7*n))-1))++n;return n;}
static void big(uint64_t v,uint8_t *p,unsigned n){for(unsigned i=0;i<n;++i)p[n-1-i]=(uint8_t)(v>>(8*i));}
static void put(Buf *b,const void *p,size_t n){if(!b->ok||n>sizeof b->bytes-b->n){b->ok=0;return;}memcpy(b->bytes+b->n,p,n);b->n+=n;}
static void head(Buf *b,uint32_t id,uint64_t size){
    uint8_t p[8];unsigned n=id_len(id);big(id,p,n);put(b,p,n);n=vint_len(size);
    big(size|((uint64_t)1<<(7*n)),p,n);put(b,p,n);
}
static void uint_el(Buf *b,uint32_t id,uint64_t value){uint8_t p[8];unsigned n=uint_len(value);big(value,p,n);head(b,id,n);put(b,p,n);}
static void sint_el(Buf *b,uint32_t id,int64_t value){
    unsigned n=1;while(n<8&&(value< -((int64_t)1<<(8*n-1))||value>(((int64_t)1<<(8*n-1))-1)))++n;
    uint8_t p[8];big((uint64_t)value,p,n);head(b,id,n);put(b,p,n);
}
static void str_el(Buf *b,uint32_t id,const char *s){size_t n=strlen(s);head(b,id,n);put(b,s,n);}
static void float_el(Buf *b,uint32_t id,double value){uint64_t bits;memcpy(&bits,&value,8);uint8_t p[8];big(bits,p,8);head(b,id,8);put(b,p,8);}
static void master(Buf *b,uint32_t id,const Buf *child){if(!child->ok){b->ok=0;return;}head(b,id,child->n);put(b,child->bytes,child->n);}
static uint64_t el_len(uint32_t id,uint64_t size){return id_len(id)+vint_len(size)+size;}
static int out_buf(GrapseeWebM *g,const Buf *b){if(!b->ok){report(g,"Internal EBML metadata bound exceeded.");return 0;}return out(g,b->bytes,b->n);}
static int out_head(GrapseeWebM *g,uint32_t id,uint64_t size){Buf b={{0},0,1};head(&b,id,size);return out_buf(g,&b);}
static int file_header(GrapseeWebM *g){
    Buf eb={{0},0,1},info={{0},0,1},video={{0},0,1},entry={{0},0,1},tracks={{0},0,1};
    uint_el(&eb,0x4286,1);uint_el(&eb,0x42f7,1);uint_el(&eb,0x42f2,4);uint_el(&eb,0x42f3,8);
    str_el(&eb,0x4282,"webm");uint_el(&eb,0x4287,2);uint_el(&eb,0x4285,2);
    if(!out_head(g,0x1a45dfa3,eb.n)||!out_buf(g,&eb))return 0;
    {const uint8_t segment[]={0x18,0x53,0x80,0x67,0x01,0xff,0xff,0xff,0xff,0xff,0xff,0xff};if(!out(g,segment,sizeof segment))return 0;}
    g->segment_start=g->written;
    uint_el(&info,0x2ad7b1,1000000);float_el(&info,0x4489,(double)g->total);
    str_el(&info,0x4d80,"Grapsee WebM");str_el(&info,0x5741,"Grapsee Notes");
    if(!out_head(g,0x1549a966,info.n)||!out_buf(g,&info))return 0;
    uint_el(&video,0xb0,(uint64_t)g->width);uint_el(&video,0xba,(uint64_t)g->height);
    uint_el(&entry,0xd7,1);uint_el(&entry,0x73c5,1);uint_el(&entry,0x83,1);uint_el(&entry,0x9c,0);str_el(&entry,0x86,"V_VP8");
    master(&entry,0xe0,&video);master(&tracks,0xae,&entry);
    return out_head(g,0x1654ae6b,tracks.n)&&out_buf(g,&tracks);
}
static int write_packet(GrapseeWebM *g,const vpx_codec_cx_pkt_t *pkt,int pts,int duration){
    if(pkt->kind!=VPX_CODEC_CX_FRAME_PKT||pkt->data.frame.pts!=pts||pkt->data.frame.sz==0||pkt->data.frame.sz>MAX_BYTES){
        report(g,"Unexpected VP8 encoder packet.");return 0;}
    const int key=(pkt->data.frame.flags&VPX_FRAME_IS_KEY)!=0;
    if(g->frames==0&&!key){report(g,"First VP8 frame was not a keyframe.");return 0;}
    Buf time={{0},0,1},extra={{0},0,1},block={{0},0,1};
    uint_el(&time,0xe7,(uint64_t)pts);uint_el(&extra,0x9b,(uint64_t)duration);
    if(!key)sint_el(&extra,0xfb,(int64_t)g->last_pts-pts);
    const uint64_t len=(uint64_t)pkt->data.frame.sz+4,group=el_len(0xa1,len)+extra.n,cluster=time.n+el_len(0xa0,group);
    const uint64_t offset=g->written-g->segment_start;
    if(key){if(g->cue_count>=MAX_FRAMES){report(g,"Too many WebM seek points.");return 0;}g->cues[g->cue_count++]=(Cue){(uint64_t)pts,offset};}
    {const uint8_t bh[]={0x81,0,0,0};put(&block,bh,sizeof bh);}
    return out_head(g,0x1f43b675,cluster)&&out_buf(g,&time)&&out_head(g,0xa0,group)&&out_head(g,0xa1,len)&&out_buf(g,&block)&&
        out(g,pkt->data.frame.buf,pkt->data.frame.sz)&&out_buf(g,&extra);
}
static Buf cue_entry(Cue c){Buf positions={{0},0,1},point={{0},0,1},result={{0},0,1};uint_el(&positions,0xf7,1);uint_el(&positions,0xf1,c.position);uint_el(&point,0xb3,c.pts);master(&point,0xb7,&positions);master(&result,0xbb,&point);return result;}
static int write_cues(GrapseeWebM *g){uint64_t n=0;for(size_t i=0;i<g->cue_count;++i){Buf b=cue_entry(g->cues[i]);if(!b.ok)return 0;n+=b.n;}
    if(!out_head(g,0x1c53bb6b,n))return 0;
    for(size_t i=0;i<g->cue_count;++i){Buf b=cue_entry(g->cues[i]);if(!out_buf(g,&b))return 0;}
    return 1;}
static int clip(int v){return v<0?0:v>255?255:v;}
static int color(uint32_t p,uint32_t matte,unsigned shift){unsigned a=p>>24;return (int)((((p>>shift)&255)*a+((matte>>shift)&255)*(255-a)+127)/255);}
static void yuv(GrapseeWebM *g,const uint32_t *p){
    const int w=g->width,h=g->height;vpx_image_t *im=&g->image;
    for(int y=0;y<h;++y)for(int x=0;x<w;++x){uint32_t v=p[y*w+x];int r=color(v,g->matte,16),gg=color(v,g->matte,8),b=color(v,g->matte,0);
        im->planes[VPX_PLANE_Y][y*im->stride[VPX_PLANE_Y]+x]=(uint8_t)clip(((66*r+129*gg+25*b+128)>>8)+16);}
    for(int y=0;y<h/2;++y)for(int x=0;x<w/2;++x){int r=0,gg=0,b=0;for(int dy=0;dy<2;++dy)for(int dx=0;dx<2;++dx){uint32_t v=p[(2*y+dy)*w+2*x+dx];r+=color(v,g->matte,16);gg+=color(v,g->matte,8);b+=color(v,g->matte,0);}r=(r+2)/4;gg=(gg+2)/4;b=(b+2)/4;
        im->planes[VPX_PLANE_U][y*im->stride[VPX_PLANE_U]+x]=(uint8_t)clip(((-38*r-74*gg+112*b+128)>>8)+128);
        im->planes[VPX_PLANE_V][y*im->stride[VPX_PLANE_V]+x]=(uint8_t)clip(((112*r-94*gg-18*b+128)>>8)+128);}
}
GrapseeWebM *grapsee_webm_open(const char *path,int w,int h,int fps,int kbps,int total,uint32_t matte,char *error,size_t error_capacity){
    if(!path||w<2||h<2||w>2048||h>2048||(w&1)||(h&1)||fps<12||fps>60||kbps<100||kbps>16000||total<40||total>600000){copy_error(error,error_capacity,"Invalid bounded VP8 export settings.");return NULL;}
    GrapseeWebM *g=calloc(1,sizeof *g);if(!g){copy_error(error,error_capacity,"Insufficient memory.");return NULL;}g->width=w;g->height=h;g->total=total;g->matte=matte;g->last_pts=-1;
    int fd=open(path,O_CREAT|O_EXCL|O_WRONLY,0600);if(fd<0){copy_error(error,error_capacity,"Could not create a new private WebM file.");free(g);return NULL;}
    g->f=fdopen(fd,"wb");if(!g->f){close(fd);unlink(path);copy_error(error,error_capacity,"Could not open private WebM stream.");free(g);return NULL;}
    vpx_codec_enc_cfg_t cfg;if(vpx_codec_enc_config_default(vpx_codec_vp8_cx(),&cfg,0)!=VPX_CODEC_OK){report(g,"VP8 encoder defaults unavailable.");goto fail;}
    cfg.g_w=(unsigned)w;cfg.g_h=(unsigned)h;cfg.g_threads=2;cfg.g_timebase.num=1;cfg.g_timebase.den=1000;cfg.g_lag_in_frames=0;
    cfg.rc_target_bitrate=(unsigned)kbps;cfg.rc_dropframe_thresh=0;cfg.kf_mode=VPX_KF_AUTO;cfg.kf_max_dist=(unsigned)fps*2;cfg.rc_end_usage=VPX_VBR;
    if(vpx_codec_enc_init(&g->codec,vpx_codec_vp8_cx(),&cfg,0)!=VPX_CODEC_OK){report(g,"VP8 encoder could not initialize.");goto fail;}g->ready=1;
    if(vpx_codec_control(&g->codec,VP8E_SET_CPUUSED,4)!=VPX_CODEC_OK){report(g,"VP8 encoder speed configuration failed.");goto fail;}
    if(!vpx_img_alloc(&g->image,VPX_IMG_FMT_I420,(unsigned)w,(unsigned)h,32)){report(g,"Could not allocate VP8 image.");goto fail;}g->allocated=1;
    if(!file_header(g))goto fail;
    return g;
fail:copy_error(error,error_capacity,g->error);grapsee_webm_close(g);unlink(path);return NULL;
}
int grapsee_webm_frame(GrapseeWebM *g,const uint32_t *pixels,size_t n,int pts,int duration){
    if(!g||g->failed||g->finished)return 0;
    if(!pixels||n!=(size_t)g->width*g->height||g->frames>=MAX_FRAMES||pts<0||duration<=0||pts>g->total||duration>g->total-pts||pts!=(g->frames==0?0:g->last_pts+g->last_duration)){
        report(g,"Invalid or noncontiguous WebM sample timing.");return 0;}
    yuv(g,pixels);
    if(vpx_codec_encode(&g->codec,&g->image,pts,(unsigned long)duration,g->frames==0?VPX_EFLAG_FORCE_KF:0,VPX_DL_GOOD_QUALITY)!=VPX_CODEC_OK){report(g,"VP8 frame encoding failed.");return 0;}
    vpx_codec_iter_t it=NULL;const vpx_codec_cx_pkt_t *pkt;int packets=0;
    while((pkt=vpx_codec_get_cx_data(&g->codec,&it))!=NULL)if(pkt->kind==VPX_CODEC_CX_FRAME_PKT){if(packets++){report(g,"VP8 encoder produced multiple packets.");return 0;}if(!write_packet(g,pkt,pts,duration))return 0;}
    if(packets!=1){report(g,"VP8 encoder did not produce exactly one visible frame.");return 0;}
    g->last_pts=pts;g->last_duration=duration;++g->frames;return 1;
}
int grapsee_webm_finish(GrapseeWebM *g){
    if(!g||g->failed||g->finished)return 0;
    if(!g->frames||g->last_pts+g->last_duration!=g->total){report(g,"WebM timeline is incomplete.");return 0;}
    if(vpx_codec_encode(&g->codec,NULL,g->total,0,0,VPX_DL_GOOD_QUALITY)!=VPX_CODEC_OK){report(g,"VP8 flush failed.");return 0;}
    vpx_codec_iter_t it=NULL;const vpx_codec_cx_pkt_t *pkt;while((pkt=vpx_codec_get_cx_data(&g->codec,&it))!=NULL)if(pkt->kind==VPX_CODEC_CX_FRAME_PKT){report(g,"Unexpected delayed VP8 frame.");return 0;}
    if(!write_cues(g)||fflush(g->f)!=0){report(g,"Could not finalize WebM.");return 0;}g->finished=1;return 1;
}
const char *grapsee_webm_error(const GrapseeWebM *g){return g?g->error:"No WebM encoder.";}
void grapsee_webm_close(GrapseeWebM *g){if(!g)return;if(g->allocated)vpx_img_free(&g->image);if(g->ready)vpx_codec_destroy(&g->codec);if(g->f)fclose(g->f);free(g);}
