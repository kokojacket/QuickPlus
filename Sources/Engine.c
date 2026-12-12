#include "Engine.h"
#include "mpv/render.h"
#include <stdlib.h>
#include <string.h>
static const char *keys[]={"dwidth","dheight","time-pos","duration","eof-reached"};
enum { KEY_COUNT = sizeof(keys)/sizeof(keys[0]) };
typedef struct {mpv_handle *m; mpv_render_context *r; double values[KEY_COUNT];} Player;
void playerClose(void *state){
 Player *p=state;
 if(!p)return;
 if(p->r)mpv_render_context_free(p->r);
 if(p->m)mpv_terminate_destroy(p->m);
 free(p);
}
void *playerCreate(int silent,int startPaused){
 Player *p=calloc(1,sizeof(Player));
 if(!p)return NULL;
 mpv_handle *m=p->m=mpv_create();
 if(!m)goto error;
 mpv_set_option_string(m,"vo","libmpv");
 mpv_set_option_string(m,"keep-open","yes");
 mpv_set_option_string(m,"config","no");
 mpv_set_option_string(m,"load-scripts","no");
 mpv_set_option_string(m,"ytdl","no");
 mpv_set_option_string(m,"sub-auto","no");
 mpv_set_option_string(m,"audio-file-auto","no");
 mpv_set_option_string(m,"access-references","no");
 mpv_set_option_string(m,"demuxer-lavf-o","protocol_whitelist=[file,pipe]");
 if(startPaused && mpv_set_option_string(m,"pause","yes")<0)goto error;
 if(silent==2){
    mpv_set_option_string(m,"audio","no");
    mpv_set_option_string(m,"sub","no");
    mpv_set_option_string(m,"vd-lavc-threads","2");
    mpv_set_option_string(m,"demuxer","lavf");
    mpv_set_option_string(m,"demuxer-lavf-o","protocol_whitelist=[file]");
 }
 if(silent)mpv_set_option_string(m,"ao","null");
 if(mpv_initialize(m)<0)goto error;
 mpv_render_param options[]={{MPV_RENDER_PARAM_API_TYPE,MPV_RENDER_API_TYPE_SW},{0}};
 if(mpv_render_context_create(&p->r,m,options)<0)goto error;
 // Synchronous property queries on the render thread can stall until mpv's
 // video output times out waiting for that same thread to render a frame.
 for(int i=0;i<KEY_COUNT;i++){
    if(mpv_observe_property(m,i+1,keys[i],i==4?MPV_FORMAT_FLAG:MPV_FORMAT_DOUBLE)<0)goto error;
 }
 return p;
error: playerClose(p);return NULL;
}
int playFile(void *state,const char *path){
 Player *p=state;
 const char *args[]={"loadfile",path,"replace",NULL};
 return mpv_command_async(p->m,1,args);
}
int failed(void *state){
 Player *p=state; int error=0;
 for(;;){
 mpv_event *e=mpv_wait_event(p->m,0);
 if(!e->event_id)return error;
 if(e->event_id==MPV_EVENT_PROPERTY_CHANGE && e->reply_userdata>=1 && e->reply_userdata<=KEY_COUNT){
    mpv_event_property *prop=e->data;
    double v=0;
    if(prop->format==MPV_FORMAT_DOUBLE)v=*(double*)prop->data;
    if(prop->format==MPV_FORMAT_FLAG)v=*(int*)prop->data;
    p->values[e->reply_userdata-1]=v;
 }
 if(e->error<0 || (e->event_id==MPV_EVENT_END_FILE && ((mpv_event_end_file*)e->data)->reason==MPV_END_FILE_REASON_ERROR))error=1;
 }
}
double number(void *state,const char *key){
 for(int i=0;i<KEY_COUNT;i++)if(!strcmp(keys[i],key))return ((Player*)state)->values[i];
 return 0;
}
void change(void *state,const char *key,double v){
 mpv_set_property_async(((Player*)state)->m,0,key,MPV_FORMAT_DOUBLE,&v);
}
int frame(void *state,int w,int h,void *pixels,int force){
 Player *p=state;
 if(!(mpv_render_context_update(p->r)&MPV_RENDER_UPDATE_FRAME)&&!force)return 0;
 int size[]={w,h};size_t stride=((w+15)/16)*64;
 mpv_render_param params[]={{MPV_RENDER_PARAM_SW_SIZE,size},{MPV_RENDER_PARAM_SW_FORMAT,"rgb0"},{MPV_RENDER_PARAM_SW_STRIDE,&stride},{MPV_RENDER_PARAM_SW_POINTER,pixels},{0}};
 return mpv_render_context_render(p->r,params)>=0;
}
int setPaused(void *state,int value){
 mpv_handle *m=((Player*)state)->m;
 return mpv_set_property_async(m,0,"pause",MPV_FORMAT_FLAG,&value);
}
int ready(void *state,int force){
 Player *p=state;
 return (mpv_render_context_update(p->r)&MPV_RENDER_UPDATE_FRAME)||force;
}
void clearLoop(void *state){
 mpv_handle *m=((Player*)state)->m;
 mpv_set_property_string(m,"ab-loop-a","no");
 mpv_set_property_string(m,"ab-loop-b","no");
}

// Acknowledge pending frames while waiting for the video geometry or
// displaying the animated opening snapshot. Keep the most recent frame.
void drainFrame(void *state){
 Player *p=state;
 if(!(mpv_render_context_update(p->r)&MPV_RENDER_UPDATE_FRAME))return;
 int skip=1;
 mpv_render_param params[]={{MPV_RENDER_PARAM_SKIP_RENDERING,&skip},{0}};
 mpv_render_context_render(p->r,params);
}
