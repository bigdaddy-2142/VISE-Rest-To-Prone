/* ABI 1.3 prefix of the public VISE interface. See
 * https://github.com/letilav0/VISE/blob/main/sdk/include/vise.h
 * Deliberately limited to the documented append-only prefix. */
#pragma once
#include <stdint.h>
#include <stddef.h>
#if defined(_MSC_VER)
#define MS __cdecl
#define EXPORT __declspec(dllexport)
#define ALIGN(n) __declspec(align(n))
#else
#define MS __attribute__((ms_abi))
#define EXPORT __attribute__((visibility("default")))
#define ALIGN(n) __attribute__((aligned(n)))
#endif
typedef int32_t status_t;
enum { OK=0, INVALID=1, ABI_MISMATCH=2, NOT_SUPPORTED=3, UNAVAILABLE=7 };
typedef struct {const char *data; size_t len;} view_t;
typedef struct {uint32_t id,generation;} handle_t;
typedef struct {uint32_t size,coff_timestamp; uint64_t base_address,image_size; view_t build;} target_t;
typedef struct {uint32_t size; uint16_t abi_major,abi_minor; view_t name,version,author;} info_t;
typedef void (MS *event_fn)(void*,view_t,view_t);
typedef struct {
 uint32_t size; uint16_t abi_major,abi_minor; void *ctx;
 void (MS *log)(void*,int32_t,view_t);
 void *register_tick,*unregister_tick;
 status_t (MS *query_capability)(void*,view_t,int32_t*);
 void *register_ui,*unregister_ui,*invoke_native,*invoke_interface,*resolve_native_name,*is_menu_open;
 status_t (MS *target_image)(void*,target_t*);
 status_t (MS *subscribe_event)(void*,view_t,event_fn,void*,handle_t*);
 status_t (MS *unsubscribe_event)(void*,handle_t);
 status_t (MS *emit_event)(void*,view_t,view_t,uint32_t);
} host_t;
_Static_assert(sizeof(host_t)==128,"VISE host ABI 1.3");
_Static_assert(sizeof(target_t)==40 && sizeof(info_t)==56,"VISE data ABI");
_Static_assert(offsetof(host_t,target_image)==96 && offsetof(host_t,subscribe_event)==104,"VISE host offsets");
