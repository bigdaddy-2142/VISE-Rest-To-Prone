"""Compile a freestanding x64 Microsoft-ABI DLL with GCC/binutils.
The linked ELF serves only as an intermediate; all code is RIP-relative.
Convert GCC CFI prologue actions to Windows x64 UNWIND_INFO so the
VISE fault guard can unwind the plugin. Refuse unexpected prologue CFI.
"""
import pathlib,struct,subprocess,re,sys
P=pathlib.Path(__file__).resolve().parent
def run(*a):return subprocess.check_output(a,cwd=P,text=True)
flags="-std=c11 -O2 -mabi=ms -fpie -ffreestanding -fno-stack-protector -fno-builtin -fno-tree-loop-distribute-patterns -fno-shrink-wrap -fno-shrink-wrap-separate -fno-optimize-sibling-calls -mno-red-zone".split()+["-ffixed-xmm"+str(i) for i in range(6,16)]
run("gcc","-c","prone.c","-o","prone.o",*flags)
assert not run("nm","-u","prone.o").strip()
run("ld","-T","linker.ld","-o","prone.elf","prone.o")
assert "There are no relocations" in run("readelf","-r","prone.elf")
for name in ("text","data"):
 run("objcopy",f"--dump-section",f".{name}={name}.bin","prone.elf")
code=(P/"text.bin").read_bytes();data=bytearray((P/"data.bin").read_bytes())
def align(x,n):return (x+n-1)&-n
symbols={}
for line in run("nm","-S","--defined-only","prone.elf").splitlines():
 fields=line.split()
 if len(fields)==4: symbols[fields[3]]=(int(fields[0],16),int(fields[1],16),fields[2])
# Derive the prologue unwind entries from GCC unwind CFI, checking that
# reg saves are actual PUSHes and allocation is a single RSP subtraction.
dis={}
for line in run("objdump","-d","-Mintel","prone.elf").splitlines():
 m=re.match(r"\s*([0-9a-f]+):\s*((?:[0-9a-f]{2} )+)\s*(.*)",line)
 if m: dis[int(m[1],16)]=(len(m[2].split()),m[3].strip())
frames=run("readelf","--debug-dump=frames","prone.elf")
fde_ranges=[(int(a,16),int(b,16)) for a,b in re.findall(r"pc=([0-9a-f]+)\.\.([0-9a-f]+)",frames)]
regno={"rbx":3,"rbp":5,"rsi":6,"rdi":7,"r12":12,"r13":13,"r14":14,"r15":15}
def unwind(start,end):
 # CFI confirms the complete set of stack modifications before first epilogue.
 snippet=frames.split(f"pc={start:016x}..{end:016x}",1)[1].split(" FDE ",1)[0]
 expected=[]
 for line in snippet.splitlines():
  if "DW_CFA_remember_state" in line or "DW_CFA_restore:" in line:break
  m=re.match(r"\s*DW_CFA_def_cfa_offset: (\d+)",line)
  if m:
   cfa=int(m[1])
   if cfa==8 or (expected and cfa<expected[-1]):break
   expected.append(cfa)
 if not expected:return bytes([1,0,0,0])
 # Decode push/sub within initial straight-line prologue; harmless mov/lea
 # may occur between pushes, e.g. MS ABI parameter register copies.
 off=start; cfa=8; codes=[]; cfas=[]; endpro=start
 while len(cfas)<len(expected) and off<start+80:
  length,ins=dis[off]; finish=off+length
  m=re.fullmatch(r"push\s+(\w+)",ins)
  a=re.fullmatch(r"sub\s+rsp,0x([0-9a-f]+)",ins)
  if m:
   assert m[1] in regno; cfa+=8
   codes.append(bytes([finish-start,(regno[m[1]]<<4)|0]));cfas.append(cfa);endpro=finish
  elif a:
   count=int(a[1],16);assert count%8==0 and count>0
   cfa+=count
   if count<=128:codes.append(bytes([finish-start,((count//8-1)<<4)|2]))
   else:codes.append(bytes([finish-start,1])+struct.pack("<H",count//8))
   cfas.append(cfa);endpro=finish
  else:
   assert re.match(r"(mov|movsxd|movzx|lea|test|cmp|xor|pxor|nop)\b",ins),ins
   assert not re.match(r"(mov|lea|xor)\s+rsp\b",ins),ins
  off=finish
 assert cfas==expected,(hex(start),cfas,expected)
 raw=b"".join(reversed(codes)); count=len(raw)//2
 return bytes([1,endpro-start,count,0])+raw+b"\0"*((-len(raw))%4)
# Sections: code, writable data, export metadata, pdata/xdata, relocation.
trva=0x1000;drva=align(trva+len(code),4096)
# Confirm link layout.
assert re.search(r"\.data\s+PROGBITS\s+0*%x\b"%drva,run("readelf","-SW","prone.elf"))
# Add a single unused absolute pointer solely to ensure a valid DIR64 base
# relocation is available. No executable code requires relocation.
base=0x180000000;ptr_off=align(len(data),8);data.extend(b"\0"*(ptr_off-len(data)));data.extend(struct.pack("<Q",base+trva))
erva=align(drva+len(data),4096);exports=bytearray(40)
names=["vise_plugin_init","vise_plugin_shutdown"]
eat=erva+len(exports);exports.extend(struct.pack("<2I",*[symbols[x][0] for x in names]))
npt=erva+len(exports);exports.extend(b"\0"*8)
ordt=erva+len(exports);exports.extend(struct.pack("<2H",0,1))
name_rva=erva+len(exports);exports.extend(b"rest-to-prone.asi\0")
for i,name in enumerate(names):
 struct.pack_into("<I",exports,npt-erva+i*4,erva+len(exports));exports.extend(name.encode()+b"\0")
struct.pack_into("<IIHHIIIIIII",exports,0,0,0,0,0,name_rva,1,2,2,eat,npt,ordt)
prva=align(erva+len(exports),4096);pdata=bytearray(len(fde_ranges)*12)
xrva=align(prva+len(pdata),4096);xdata=bytearray()
for i,(start,end) in enumerate(sorted(fde_ranges)):
 # All functions with CFI are compiled from our source.
 assert any(s==start and s+length==end and typ.lower()=="t" for s,length,typ in symbols.values())
 struct.pack_into("<III",pdata,i*12,start,end,xrva+len(xdata))
 xdata.extend(unwind(start,end))
pdata_size=len(pdata)
rrva=align(xrva+len(xdata),4096);reloc=struct.pack("<IIHH",drva,12,0xA000|ptr_off,0)
irva=align(rrva+len(reloc),4096)
idata=bytearray(40)
lookup=irva+len(idata);idata.extend(b"\0"*32)
dllname=irva+len(idata);idata.extend(b"KERNEL32.dll\0")
iat=symbols["os_imports"][0];assert symbols["os_imports"][1]==32
for i,name in enumerate(["VirtualQuery","VirtualProtect","FlushInstructionCache"]):
 if len(idata)%2:idata.append(0)
 hint=irva+len(idata);idata.extend(b"\0\0"+name.encode()+b"\0")
 struct.pack_into("<Q",idata,lookup-irva+i*8,hint)
 struct.pack_into("<Q",data,iat-drva+i*8,hint)
struct.pack_into("<IIIII",idata,0,lookup,0,0,dllname,iat)
sections=[(".text",trva,code,0x60000020),(".data",drva,bytes(data),0xc0000040),(".edata",erva,bytes(exports),0x40000040),(".pdata",prva,bytes(pdata),0x40000040),(".xdata",xrva,bytes(xdata),0x40000040),(".reloc",rrva,reloc,0x42000040),(".idata",irva,bytes(idata),0x40000040)]
headers=align(0x80+4+20+240+40*len(sections),512)
image_size=align(irva+len(idata),4096)
dos=bytearray(0x80);dos[:2]=b"MZ";struct.pack_into("<I",dos,0x3c,0x80)
coff=struct.pack("<HHIIIHH",0x8664,len(sections),0,0,0,240,0x2022)
opt=bytearray(240)
struct.pack_into("<HBBIIIIIQII",opt,0,0x20b,14,0,align(len(code),512),sum(align(len(s[2]),512) for s in sections[1:]),0,0,trva,base,4096,512)
struct.pack_into("<6H",opt,40,6,0,0,0,6,0)
struct.pack_into("<III",opt,52,0,image_size,headers)
struct.pack_into("<IHH",opt,64,0,2,0x0160) # GUI, ASLR/high entropy/NX
struct.pack_into("<QQQQII",opt,72,0x100000,0x1000,0x100000,0x1000,0,16)
for i,va,sz in [(0,erva,len(exports)),(3,prva,pdata_size),(5,rrva,len(reloc)),(1,irva,40),(12,iat,32)]:
 struct.pack_into("<II",opt,112+i*8,va,sz)
header=dos+b"PE\0\0"+coff+opt;raw=bytearray();cur=headers
for name,va,contents,flags in sections:
 size=align(len(contents),512)
 header+=struct.pack("<8sIIIIIIHHI",name.encode(),len(contents),va,size,cur,0,0,0,0,flags)
 raw.extend(contents+b"\0"*(size-len(contents)));cur+=size
out=P.parent/"plugins"/"rest-to-prone.asi";out.write_bytes(header+b"\0"*(headers-len(header))+raw)
print(f"Built {out.name}: {out.stat().st_size} bytes; {len(fde_ranges)} x64 unwind records; three Windows memory API imports.")
