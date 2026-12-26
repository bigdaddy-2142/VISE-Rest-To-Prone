local tick,unload,menu,callbacks,store,pad,vehicle,dead,menu_busy,blur,events,blocks,requests
local function load(saved,response)
 store=saved;pad=false;vehicle=false;dead=false;menu_busy=false;blur=false
 callbacks={};events={};blocks=0;requests=0
 _G.require=function(name)
  assert(name=="ui_kit")
  return {
   toggle=function(label,value,cb)return {label=label,value=value,on_change=cb} end,
   info=function(label,text)return {label=label,text=text} end,
   menu=function(title,rows)assert(title=="Prone Mode");return {rows=rows} end,
   register=function(name,m)menu=m end,
   tick=function()end,busy=function()return menu_busy end,close_all=function()end
  }
 end
 vise={
  log=function()end,
  storage={get=function(k)return store end,set=function(k,v)store=v;return true end},
  input={pad_is_down=function(b)assert(b=="CIRCLE");return pad end},
  native={
   available=function()return true end,handle_valid=function(h)return h=="valid" end,
   call=function(name,sig,...)
    if name=="GRAPHICS::_IS_ANIMPOSTFX_STACKHASH_PLAYING" then return blur end
    if name=="PLAYER::PLAYER_PED_ID" then return "valid" end
    if name=="ENTITY::DOES_ENTITY_EXIST" then return true end
    if name=="ENTITY::IS_ENTITY_DEAD" then return dead end
    if name=="PED::IS_PED_IN_ANY_VEHICLE" then assert(sig=="h,b,b,b->b");return vehicle end
    if name=="PED::IS_PED_RAGDOLL" or name=="PED::IS_PED_SWIMMING" then return false end
    if name=="PAD::IS_CONTROL_PRESSED" then return pad end
    if name=="PAD::DISABLE_CONTROL_ACTION" then
     local k,h,b=...;assert(k==0 and h==0xDB096B85 and b==false);blocks=blocks+1;return
    end
    error("unexpected "..name)
   end
  },
  events={
   on=function(n,f)callbacks[n]=f;return 1 end,
   emit=function(n,v)
    events[#events+1]={n,v}
    if n=="prone.rest.direct.config.v2" and response then callbacks["prone.rest.direct.status.v2"](v and "ready" or "disabled") end
    if n=="prone.rest.direct.toggle.v2" then requests=requests+1;callbacks["prone.rest.direct.result.v2"]("prone_requested") end
    return 0
   end
  },
  on_tick=function(f)tick=f end,on_unload=function(f)unload=f end
 }
 dofile("scripts/rest-to-prone.luau");tick(.016)
end
local function press(seconds)
 pad=true
 for i=1,math.ceil(seconds/.025) do tick(.025) end
end
local function release()pad=false;tick(.025)end
load(nil,true)
assert(menu.rows[1].value==true and menu.rows[2].text=="Ready - hold Circle")
press(.1);release();assert(requests==0 and blocks==0)
press(.5);assert(requests==1 and blocks>0 and menu.rows[3].text=="Prone requested")
press(1);assert(requests==1)
release();press(.5);release();assert(requests==2)
vehicle=true;press(.5);release();assert(requests==2);vehicle=false
dead=true;press(.5);release();assert(requests==2);dead=false
menu_busy=true;press(.5);release();assert(requests==2);menu_busy=false
blur=true;press(.5);release();assert(requests==2);blur=false
menu.rows[1].on_change(false);tick(.016);assert(store==false);press(.6);release();assert(requests==2)
menu.rows[1].on_change(true);tick(.016);press(.5);release();assert(requests==3)
unload();assert(events[#events][2]==false)
load(nil,false);press(.6);release();assert(requests==0 and blocks==0)
load(false,true);assert(menu.rows[1].value==false and menu.rows[2].text=="Disabled")
print("PASS: Circle short tap, long hold once, suppression across hold/release, second toggle, menu and on-foot guards, persistence, missing helper, unload.")
