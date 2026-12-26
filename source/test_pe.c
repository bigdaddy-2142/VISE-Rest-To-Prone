#define _GNU_SOURCE
#include "abi.h"
#include "build_signature.h"
#include <sys/mman.h>
#include <stdio.h>
#include <stdlib.h>
#include <assert.h>
#include <string.h>
#define V(s) ((view_t){s,sizeof(s)-1})
static uint8_t *game,*root,*mid,*ped,*indices,*pool,*comp;
static int present=1,stamp_good=1,subscribed=0,removed=0,transitions=0,stands=0,decline=0,expected_mode=2;
static char state[40],result[40];
static event_fn cfg,toggle;
typedef struct {void *base,*allocation;uint32_t allocation_protect;uint16_t partition,pad;size_t length;uint32_t state,protect,type,pad2;} mbi_t;
static void* MS resolve_cb(uint32_t h){assert(h==0x60001);return comp;}
static uint8_t MS set_cb(uint32_t h,uint32_t mode,uint8_t a,uint8_t b){
 assert(h==0x60001&&mode==expected_mode&&a==1&&b==1);transitions++;
 assert(*(uint32_t*)(mid+0x500)==1);
 assert(!(comp[0x170]&0x40));if(mode==2)assert(!(comp[0x174]&0x20));
 if(!decline){*(uint32_t*)(comp+0x18)=mode;return 1;}
 return 0;
}
static void MS stand_cb(void*p,uint32_t mode){assert(p==comp+0x10&&!mode);stands++;*(uint32_t*)(comp+0x18)=0;}
static void jump(uint32_t rva,void*p){uint8_t*s=game+rva;s[0]=0x48;s[1]=0xb8;memcpy(s+2,&p,8);s[10]=0xff;s[11]=0xe0;}
static void fingerprints(void){
 for(unsigned i=0;i<sizeof(signatures)/sizeof(signatures[0]);i++)memcpy(game+signatures[i].rva,signatures[i].bytes,24);
 memcpy(game+BRANCH_RVA,original,6);
}
/* Game signatures pass before we replace mock function entry points with
 * trampolines; all actual plugin machine code is exercised. */
static size_t MS query(const void*p,mbi_t*m,size_t len){
 assert(len==48);
 uintptr_t a=(uintptr_t)p;uint8_t*b=NULL;size_t n=0;uint32_t prot=4;
 if(a>=(uintptr_t)game&&a<(uintptr_t)game+IMAGE_SIZE){b=game;n=IMAGE_SIZE;prot=0x40;}
 else {
  uint8_t*pages[]={root,mid,ped,indices,pool,comp};
  for(unsigned i=0;i<6;i++)if(a>=(uintptr_t)pages[i]&&a<(uintptr_t)pages[i]+4096){b=pages[i];n=4096;break;}
 }
 if(!b)return 0;
 if(p==comp){jump(RESOLVE_RVA,resolve_cb);jump(SET_POSTURE_RVA,set_cb);jump(STAND_FALLBACK_RVA,stand_cb);}
 *m=(mbi_t){.base=b,.allocation=b,.length=n,.state=0x1000,.protect=prot,.type=0x20000};return 48;
}
static void MS log_cb(void*u,int32_t l,view_t m){assert(m.data&&m.len);}
static status_t MS cap_cb(void*u,view_t n,int32_t*out){assert(n.len==6&&!memcmp(n.data,"events",6));*out=1;return OK;}
static status_t MS target_cb(void*u,target_t*t){if(!present)return UNAVAILABLE;*t=(target_t){sizeof(*t),stamp_good?IMAGE_TIMESTAMP:0,(uint64_t)(uintptr_t)game,IMAGE_SIZE,V("1.0.2.1")};return OK;}
static status_t MS sub_cb(void*u,view_t n,event_fn f,void*p,handle_t*h){
 if(memmem(n.data,n.len,"config",6))cfg=f;else if(memmem(n.data,n.len,"toggle",6))toggle=f;else abort();*h=(handle_t){++subscribed,1};return OK;
}
static status_t MS unsub_cb(void*u,handle_t h){assert(h.generation==1);removed++;return OK;}
static status_t MS emit_cb(void*u,view_t n,view_t p,uint32_t flags){
 char*s=memmem(n.data,n.len,"result",6)?result:state;assert(p.len<40);memcpy(s,p.data,p.len);s[p.len]=0;return OK;
}
static uint16_t u16(const uint8_t*p){uint16_t n;memcpy(&n,p,2);return n;}
static uint32_t u32(const uint8_t*p){uint32_t n;memcpy(&n,p,4);return n;}
static void *map_pe(const char *file){
 FILE*f=fopen(file,"rb");assert(f);fseek(f,0,SEEK_END);long len=ftell(f);rewind(f);
 uint8_t *b=malloc(len);assert(fread(b,1,len,f)==(size_t)len);fclose(f);
 uint8_t *pe=b+u32(b+0x3c);assert(!memcmp(pe,"PE\0\0",4));uint16_t n=u16(pe+6);uint8_t*opt=pe+24;
 uint32_t sz=u32(opt+56);uint8_t*img=mmap(0,sz,PROT_READ|PROT_WRITE|PROT_EXEC,MAP_PRIVATE|MAP_ANONYMOUS,-1,0);assert(img!=MAP_FAILED);
 memcpy(img,b,u32(opt+60));
 for(int i=0;i<n;i++){uint8_t*s=opt+u16(pe+20)+40*i;memcpy(img+u32(s+12),b+u32(s+20),u32(s+16));}
 free(b);return img;
}
static void *get_proc(uint8_t*b,const char *name){
 uint8_t*e=b+u32(b+u32(b+0x3c)+24+112);
 for(unsigned i=0;i<u32(e+24);i++){
  char*s=(char*)b+u32(b+u32(e+32)+i*4);
  if(!strcmp(s,name))return b+u32(b+u32(e+28)+u16(b+u32(e+36)+i*2)*4);
 }return 0;
}


static uint8_t*page(void){void*p=mmap(0,4096,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANONYMOUS,-1,0);assert(p!=MAP_FAILED);return p;}
static void send(event_fn f,const char*s){f(0,V("event"),(view_t){s,strlen(s)});fingerprints();}
#define E(s) "\"" s "\""
int main(void){
 uint8_t*img=map_pe("../plugins/rest-to-prone.asi");uint8_t*opt=img+u32(img+0x3c)+24;
 uint32_t iat=u32(opt+112+12*8);assert(iat);void *funcs[]={query,0,0,0};memcpy(img+iat,funcs,sizeof(funcs));
 status_t(MS *init)(const host_t*,info_t*)=get_proc(img,"vise_plugin_init");void(MS *shutdown)(const host_t*)=get_proc(img,"vise_plugin_shutdown");assert(init&&shutdown);
 host_t h={.size=sizeof(h),.abi_major=1,.abi_minor=3,.log=log_cb,.query_capability=cap_cb,.target_image=target_cb,.subscribe_event=sub_cb,.unsubscribe_event=unsub_cb,.emit_event=emit_cb};
 info_t info={0};assert(init(&h,&info)==OK&&subscribed==2);
 game=mmap(0,IMAGE_SIZE,PROT_READ|PROT_WRITE|PROT_EXEC,MAP_PRIVATE|MAP_ANONYMOUS,-1,0);assert(game!=MAP_FAILED);
 root=page();mid=page();ped=page();indices=page();pool=page();comp=page();fingerprints();
 present=0;send(cfg,"true");assert(!strcmp(state,E("waiting")));present=1;
 stamp_good=0;send(cfg,"true");assert(!strcmp(state,E("mismatch")));stamp_good=1;
 game[BRANCH_RVA]=0xcc;send(cfg,"true");assert(!strcmp(state,E("conflict")));
 send(cfg,"true");assert(!strcmp(state,E("ready")));
 send(toggle,"true");assert(!strcmp(result,E("posture_unavailable"))&&!transitions);
 *(uintptr_t*)(game+CONFIG_RVA)=(uintptr_t)root;*(uintptr_t*)(root+0x20)=(uintptr_t)mid;
 *(uintptr_t*)(game+PLAYER_RVA)=(uintptr_t)ped;*(uint32_t*)(ped+0x9c)=0x60001;
 *(uint32_t*)(game+POSTURE_STRIDE_RVA)=64;*(uintptr_t*)(game+POSTURE_INDEX_RVA)=(uintptr_t)indices;
 *(uint16_t*)(indices+(64+44)*2)=0;
 *(uintptr_t*)(game+POSTURE_POOL_RVA)=(uintptr_t)pool;*(uintptr_t*)(pool+0x2c0)=(uintptr_t)comp;*(uintptr_t*)(pool+0x2c8)=4096;
 comp[0x170]=0x40;comp[0x174]=0x20;
 send(toggle,"false");assert(!transitions);
 send(toggle,"true");assert(transitions==1&&!strcmp(result,E("prone_requested"))&&*(uint32_t*)(comp+0x18)==2);
 expected_mode=0;send(toggle,"true");assert(transitions==2&&!strcmp(result,E("standing"))&&*(uint32_t*)(comp+0x18)==0);
 expected_mode=2;send(toggle,"true");assert(transitions==3);
 expected_mode=0;decline=1;send(toggle,"true");assert(transitions==4&&stands==1&&!strcmp(result,E("standing")));decline=0;
 send(cfg,"false");assert(!strcmp(state,E("disabled"))&&*(uint32_t*)(mid+0x500)==0);
 send(toggle,"true");assert(transitions==4);
 send(cfg,"true");expected_mode=2;*(uint32_t*)(mid+0x500)=1;send(toggle,"true");
 expected_mode=0;send(toggle,"true");send(cfg,"false");assert(*(uint32_t*)(mid+0x500)==1);
 shutdown(&h);assert(removed==2);
 puts("PASS: actual PE, build/branch gates, local ped/pool validation, native parameter and transient masks, prone/stand/fallback, disable flag ownership, shutdown.");
}
