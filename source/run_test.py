import ctypes as C
import os
from pathlib import Path
base=Path(__file__).resolve().parent
script=base/(__import__("sys").argv[1] if len(__import__("sys").argv)>1 else "test.lua")
os.chdir(base if (base/"scripts").is_dir() else base.parent)
lib=C.CDLL('liblua5.4.so.0')
lib.luaL_newstate.restype=C.c_void_p
lib.luaL_openlibs.argtypes=[C.c_void_p]
lib.luaL_loadfilex.argtypes=[C.c_void_p,C.c_char_p,C.c_char_p]
lib.lua_pcallk.argtypes=[C.c_void_p,C.c_int,C.c_int,C.c_int,C.c_longlong,C.c_void_p]
lib.lua_tolstring.argtypes=[C.c_void_p,C.c_int,C.c_void_p]
lib.lua_tolstring.restype=C.c_char_p
lib.lua_close.argtypes=[C.c_void_p]
L=lib.luaL_newstate()
lib.luaL_openlibs(L)
status=lib.luaL_loadfilex(L,os.fsencode(script),None)
if status==0:status=lib.lua_pcallk(L,0,0,0,0,None)
if status: print(lib.lua_tolstring(L,-1,None).decode())
lib.lua_close(L)
raise SystemExit(status)
