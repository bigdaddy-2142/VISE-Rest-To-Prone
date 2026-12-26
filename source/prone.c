/* Rest to Prone v2. Direct posture transition, no executable patches.
 * Verified game image only; called synchronously from VISE script tick.
 */
#include "abi.h"
#include "build_signature.h"
#define V(s) ((view_t){s,sizeof(s)-1})
#define CONFIG "prone.rest.direct.config.v2"
#define TOGGLE "prone.rest.direct.toggle.v2"
#define STATE "prone.rest.direct.status.v2"
#define RESULT "prone.rest.direct.result.v2"
typedef struct {void *base,*allocation;uint32_t allocation_protect;uint16_t partition,pad;size_t length;uint32_t state,protect,type,pad2;} mbi_t;
_Static_assert(sizeof(mbi_t)==48,"Windows x64 MEMORY_BASIC_INFORMATION");
typedef struct {size_t(MS *query)(const void*,mbi_t*,size_t);int(MS *protect)(void*,size_t,uint32_t,uint32_t*);int(MS *flush)(void*,const void*,size_t);void *end;} imports_t;
__attribute__((section(".data"))) imports_t os_imports={0};
typedef uint8_t(MS *transition_fn)(uint32_t,uint32_t,uint8_t,uint8_t);
typedef void*(MS *resolver_fn)(uint32_t);
typedef void(MS *stand_fn)(void*,uint32_t);
static const host_t *host;
static handle_t cfg_sub,toggle_sub;
static uintptr_t field_owner,field_root,field_mid;
static int previous=-1,enabled=0;
enum {DISABLED,ACTIVE,WAITING,MISMATCH,CONFLICT,FAULT};
static int same(const void *a,const void *b,unsigned n){
 const unsigned char*x=a,*y=b;
 for(unsigned i=0;i<n;i++)if(x[i]!=y[i])return 0;
 return 1;
}
static int mem_ok(uintptr_t a,size_t n,int kind){
 if(!n||a<0x10000||a>0x00007fffffffffffull-n)return 0;
 mbi_t m;
 if(os_imports.query((const void*)a,&m,sizeof(m))!=sizeof(m))return 0;
 uintptr_t b=(uintptr_t)m.base;
 if(m.state!=0x1000||a<b||a-b>m.length||n>m.length-(a-b)||(m.protect&0x100))return 0;
 uint32_t p=m.protect&0xff;
 if(kind==2)return p==0x20||p==0x40||p==0x80;
 if(kind==1)return p==4||p==8||p==0x40||p==0x80;
 return p==2||p==4||p==8||p==0x20||p==0x40||p==0x80;
}
static int game_target(uintptr_t *b){
 target_t t={sizeof(t),0,0,0,{0,0}};
 if(host->target_image(host->ctx,&t)!=OK||!t.base_address)return WAITING;
 if(t.image_size!=IMAGE_SIZE||t.coff_timestamp!=IMAGE_TIMESTAMP||t.build.len!=7||!t.build.data||!same(t.build.data,"1.0.2.1",7))return MISMATCH;
 uintptr_t a=(uintptr_t)t.base_address;
 if(a<0x10000||a>0x00007fffffffffffull-IMAGE_SIZE)return MISMATCH;
 for(unsigned i=0;i<sizeof(signatures)/sizeof(signatures[0]);i++){
  uintptr_t p=a+signatures[i].rva;
  if(!mem_ok(p,24,2)||!same((const void*)p,signatures[i].bytes,24))return MISMATCH;
 }
 if(!mem_ok(a+BRANCH_RVA,6,2))return MISMATCH;
 if(!same((void*)(a+BRANCH_RVA),original,6))return CONFLICT;
 *b=a;return ACTIVE;
}
static int read_ptr(uintptr_t p,uintptr_t*out){
 if((p&7)||!mem_ok(p,8,0))return 0;
 uintptr_t v=__atomic_load_n((uintptr_t*)p,__ATOMIC_ACQUIRE);
 if(v<0x10000||v>0x00007fffffffffffull-0x504||(v&7))return 0;
 *out=v;return 1;
}
static uintptr_t flag_ptr(uintptr_t b,uintptr_t*r,uintptr_t*m){
 if(!read_ptr(b+CONFIG_RVA,r)||!read_ptr(*r+0x20,m))return 0;
 uintptr_t f=*m+0x500;
 return mem_ok(f,4,1)?f:0;
}
static void clear_field(void){field_owner=field_root=field_mid=0;}
static void release_field(uintptr_t b){
 if(!field_owner)return;
 uintptr_t r=0,m=0,f=flag_ptr(b,&r,&m);
 if(f==field_owner&&r==field_root&&m==field_mid){
  uint32_t expected=1;
  __atomic_compare_exchange_n((uint32_t*)f,&expected,0,0,__ATOMIC_SEQ_CST,__ATOMIC_SEQ_CST);
 }
 clear_field();
}
static int allow_prone(uintptr_t b){
 uintptr_t r=0,m=0,f=flag_ptr(b,&r,&m);
 if(!f)return WAITING;
 uint32_t val=__atomic_load_n((uint32_t*)f,__ATOMIC_ACQUIRE);
 if(val>1)return MISMATCH;
 if(field_owner&&(f!=field_owner||r!=field_root||m!=field_mid))clear_field();
 if(val==0){
  uint32_t expected=0;
  if(__atomic_compare_exchange_n((uint32_t*)f,&expected,1,0,__ATOMIC_SEQ_CST,__ATOMIC_SEQ_CST)){
   field_owner=f;field_root=r;field_mid=m;
  }else if(expected!=1)return WAITING;
 }
 return ACTIVE;
}
/* Derive the same local ped handle and component as the original trainer.
 * Validate all pool reads before calling the game's resolver. */
static uintptr_t component(uintptr_t b,uint32_t *handle){
 uintptr_t ped=0,indices=0,pool=0,base=0;
 if(!read_ptr(b+PLAYER_RVA,&ped)||!mem_ok(ped+0x9c,4,0))return 0;
 uint32_t h=__atomic_load_n((uint32_t*)(ped+0x9c),__ATOMIC_ACQUIRE);
 if((h&0x3e0000)!=0x60000)return 0;
 if(!mem_ok(b+POSTURE_STRIDE_RVA,4,0)||!read_ptr(b+POSTURE_INDEX_RVA,&indices)||!read_ptr(b+POSTURE_POOL_RVA,&pool))return 0;
 uint32_t stride=*(uint32_t*)(b+POSTURE_STRIDE_RVA);
 if(stride<45||stride>4096)return 0;
 uintptr_t offset=((uintptr_t)(h&0x1ffff)*stride+0x2c)*2;
 if(offset>0x7fffffffu||!mem_ok(indices+offset,2,0))return 0;
 uint16_t idx=*(uint16_t*)(indices+offset);
 if(idx==0xffff||!read_ptr(pool+0x2c0,&base)||!mem_ok(pool+0x2c8,8,0))return 0;
 uintptr_t item_size=*(uintptr_t*)(pool+0x2c8);
 if(item_size<0x178||item_size>0x100000)return 0;
 uintptr_t p=base+idx*item_size;
 if(p<base||!mem_ok(p,0x178,1))return 0;
 resolver_fn resolve=(resolver_fn)(b+RESOLVE_RVA);
 if((uintptr_t)resolve(h)!=p)return 0;
 if(*(uint32_t*)(p+0x18)>16)return 0;
 *handle=h;return p;
}
static void report(int s){
 const view_t states[]={V("\"disabled\""),V("\"ready\""),V("\"waiting\""),V("\"mismatch\""),V("\"conflict\""),V("\"fault\"")};
 if(s!=previous){previous=s;host->log(host->ctx,s>=MISMATCH?3:2,states[s]);}
 host->emit_event(host->ctx,V(STATE),states[s],3);
}
static void result(view_t s){
 host->log(host->ctx,2,s);
 host->emit_event(host->ctx,V(RESULT),s,3);
}
static void MS config(void*u,view_t n,view_t p){
 (void)u;(void)n;
 if(!p.data)return;
 if(p.len==4&&same(p.data,"true",4))enabled=1;
 else if(p.len==5&&same(p.data,"false",5))enabled=0;
 else return;
 uintptr_t b=0;int st=game_target(&b);
 if(!enabled){
  if(st==ACTIVE&&field_owner){
   uint32_t h=0;uintptr_t c=component(b,&h);
   /* Don't turn the feature flag off while a native prone transition is live. */
   if(c&&*(uint32_t*)(c+0x18)!=2)release_field(b);
  }
  report(DISABLED);return;
 }
 report(st);
}
static void MS toggle(void*u,view_t n,view_t p){
 (void)u;(void)n;
 if(!enabled||!p.data||p.len!=4||!same(p.data,"true",4))return;
 uintptr_t b=0;int st=game_target(&b);
 if(st!=ACTIVE){report(st);return;}
 uint32_t h=0;uintptr_t c=component(b,&h);
 if(!c){result(V("\"posture_unavailable\""));return;}
 st=allow_prone(b);if(st!=ACTIVE){report(st);return;}
 uint32_t state=*(uint32_t*)(c+0x18),desired=(state==2)?0:2;
 /* Match trainer's one-shot native transition and the two transient masks. */
 __atomic_fetch_and((uint8_t*)(c+0x170),(uint8_t)~0x40,__ATOMIC_SEQ_CST);
 if(desired==2)__atomic_fetch_and((uint32_t*)(c+0x174),~0x20u,__ATOMIC_SEQ_CST);
 transition_fn set=(transition_fn)(b+SET_POSTURE_RVA);
 uint8_t accepted=set(h,desired,1,1);
 /* Match the trainer's stand-up fallback only if still prone. */
 uint32_t h2=0;uintptr_t c2=component(b,&h2);
 if(c2!=c||h2!=h){result(V("\"posture_changed\""));return;}
 uint32_t now=*(uint32_t*)(c+0x18);
 if(desired==0&&now==2){
  __atomic_fetch_and((uint32_t*)(c+0x174),~0x20u,__ATOMIC_SEQ_CST);
  stand_fn stand=(stand_fn)(b+STAND_FALLBACK_RVA);
  stand((void*)(c+0x10),0);
  now=*(uint32_t*)(c+0x18);
 }
 if(desired==2)result(accepted||now==2?V("\"prone_requested\""):V("\"prone_declined\""));
 else result(now!=2?V("\"standing\""):V("\"stand_declined\""));
}
EXPORT status_t MS vise_plugin_init(const host_t*h,info_t*info){
 if(!h||!info||h->size<sizeof(host_t)||h->abi_major!=1||h->abi_minor<3)return ABI_MISMATCH;
 if(!h->log||!h->query_capability||!h->target_image||!h->subscribe_event||!h->unsubscribe_event||!h->emit_event||!os_imports.query)return INVALID;
 int32_t cap=0;if(h->query_capability(h->ctx,V("events"),&cap)!=OK||!cap)return NOT_SUPPORTED;
 host=h;enabled=0;previous=-1;clear_field();
 *info=(info_t){sizeof(*info),1,3,V("Rest to Prone Direct"),V("2.0.0"),V("Rest to Prone")};
 status_t s=h->subscribe_event(h->ctx,V(CONFIG),config,0,&cfg_sub);
 if(s!=OK)return s;
 s=h->subscribe_event(h->ctx,V(TOGGLE),toggle,0,&toggle_sub);
 if(s!=OK){h->unsubscribe_event(h->ctx,cfg_sub);return s;}
 h->log(h->ctx,2,V("Rest to Prone v2: direct native ready"));
 return OK;
}
EXPORT void MS vise_plugin_shutdown(const host_t*h){
 if(host){
  uintptr_t b=0;
  if(game_target(&b)==ACTIVE&&field_owner){
   uint32_t id=0;uintptr_t c=component(b,&id);
   if(c&&*(uint32_t*)(c+0x18)!=2)release_field(b);
  }
  if(h&&h->unsubscribe_event){
   if(cfg_sub.id)h->unsubscribe_event(h->ctx,cfg_sub);
   if(toggle_sub.id)h->unsubscribe_event(h->ctx,toggle_sub);
  }
 }
 enabled=0;host=0;
}
