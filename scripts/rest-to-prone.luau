-- Rest to Prone v1.1: DualSense Circle/B long-press -> direct native posture.
-- Requires plugins/rest-to-prone.asi from this same version.
local CONFIG="prone.rest.direct.config.v2"
local TOGGLE="prone.rest.direct.toggle.v2"
local STATE="prone.rest.direct.status.v2"
local RESULT="prone.rest.direct.result.v2"
local DUCK=0xDB096B85 -- INPUT_DUCK (stock VISE UI kit)
local HOLD=0.25 -- preserve a normal quick tap; intercept before a longer Rest hold
local enabled=true
local ok,saved=pcall(vise.storage.get,"replace_rest")
if ok and type(saved)=="boolean" then enabled=saved end
local names={waiting="Waiting for game",ready="Ready - hold Circle",disabled="Disabled",
 mismatch="Unsupported game build",conflict="Disable old prone branch patch",
 fault="Native helper fault",missing="Companion ASI not responding",unavailable="VISE events unavailable"}
local results={prone_requested="Prone requested",standing="Standing",prone_declined="Prone declined by game",
 stand_declined="Stand-up blocked",posture_unavailable="Posture component unavailable",posture_changed="Player changed"}
local state="missing"
local menu,kit
local clock,last_reply,next_send=0,-100,0
local events=vise.events
local ready=false
local held,armed,consumed,was_down=0,false,false,false
local function log(s) vise.log("[Rest to Prone v1.1] "..s) end
local function show(row,s)
 if menu and menu.rows and menu.rows[row] then menu.rows[row].text=s end
end
local function set_state(s)
 if state~=s then state=s;log(names[s] or s) end
 show(2,names[s] or s)
end
local function reset()
 held,armed,consumed,was_down=0,false,false,false
end
if events and type(events.on)=="function" and type(events.emit)=="function" then
 ready=pcall(function()
  events.on(STATE,function(a,b)
   local s=a;if a==STATE then s=b end
   if type(s)=="string" and names[s] then last_reply=clock;set_state(s) end
  end)
  events.on(RESULT,function(a,b)
   local s=a;if a==RESULT then s=b end
   if type(s)=="string" and results[s] then show(3,results[s]);log(results[s]) end
  end)
 end)
end
local function set_enabled(v)
 if type(v)~="boolean" then return end
 enabled=v;reset();next_send=0
 local success,res=pcall(vise.storage.set,"replace_rest",v)
 if not success or res==false then log("Settings could not be saved") end
end
local function send(n,v)
 if not ready then return false end
 return pcall(events.emit,n,v)
end
local function native(name,sig,...)
 local success,ret=pcall(vise.native.call,name,sig,...)
 return success,ret
end
local function menu_open()
 if kit and type(kit.busy)=="function" then
  local success,busy=pcall(kit.busy)
  if success and busy then return true end
 end
 -- Stock VISE pause look also covers the other scripts' F7 menus.
 local success,playing=native("GRAPHICS::_IS_ANIMPOSTFX_STACKHASH_PLAYING","u32->b",0xF4089660)
 return success and playing==true
end
local function eligible()
 if not vise.native or not vise.native.available() or menu_open() then return false end
 local success,ped=native("PLAYER::PLAYER_PED_ID","->h")
 if not success or not vise.native.handle_valid(ped) then return false end
 local a,exists=native("ENTITY::DOES_ENTITY_EXIST","h->b",ped)
 local b,dead=native("ENTITY::IS_ENTITY_DEAD","h->b",ped)
 local c,veh=native("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)
 local d,ragdoll=native("PED::IS_PED_RAGDOLL","h->b",ped)
 local e,swimming=native("PED::IS_PED_SWIMMING","h->b",ped)
 return a and exists==true and b and dead==false and c and veh==false and d and ragdoll==false and e and swimming==false
end
local function block_duck()
 -- Same verified signature and polarity used by stock ui_kit_game.luau to
 -- suppress the gameplay action during a menu. No raw gamepad masking.
 return native("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,DUCK,false)
end
local function raw_circle()
 if not vise.input or type(vise.input.pad_is_down)~="function" then return false end
 local success,down=pcall(vise.input.pad_is_down,"CIRCLE")
 return success and down==true
end
local function input(dt)
 local down=raw_circle()
 if not enabled or state~="ready" then
  reset()
  -- Don't arm on a Circle already held when a helper becomes ready.
  was_down=down
  return
 end
 if down then
  if not was_down then
   armed=eligible();held=0;consumed=false
   if armed then
    local success,duck=native("PAD::IS_CONTROL_PRESSED","i32,u32->b",0,DUCK)
    log("Circle down; mapped INPUT_DUCK="..tostring(success and duck==true))
   end
  end
  if armed then
   if menu_open() then armed=false
   else
    held=held+dt
    if not consumed and held>=HOLD then
     consumed=true
     if eligible() then
      local suppressed=block_duck()
      if not suppressed then log("Crouch suppression call failed") end
      show(3,"Requesting native posture...")
      if not send(TOGGLE,true) then show(3,"Transition event failed") end
     else armed=false end
    elseif consumed then
     block_duck()
    end
   end
  end
 else
  -- One final suppression on the physical release frame. A quick tap has
  -- never been suppressed. No persistent disable or synthetic key injection.
  if was_down and armed and consumed and not menu_open() then block_duck() end
  held,armed,consumed=0,false,false
 end
 was_down=down
end
-- BEGIN STANDALONE HUB HOST
-- UI kit v0.2 runs a separate copy per script. Its shared Mods event
-- elects the lexicographically first registered owner as host. Register
-- our own Prone Mode entry under a unique, early-sorting owner so
-- the stock hub bindings in other VMs defer to this script. This is
-- the actual Prone Mode entry, not an extra/hidden dummy entry.
-- We use the original kit widgets, focus API and input combo handling.
local HUB_EVENT = "vise.ui_kit.mods"
local HUB_NAME = "Prone Mode"
local HUB_DESC = "Native Prone instead of Rest with Circle/B."
local hub = {
    token={}, owner=nil, entries={}, active=false, subscribed=false,
    menu=nil, next_announce=0, cycle=0, toggled=-1,
    return_owner=nil, return_pending=false, external_open=false, external_back=false,
}
-- Police Lights v2.2 sorts earlier and remains the host when installed.
hub.owner="!resttoprone:"..tostring(hub.token)
local suppress_vise_controller=true
do
    local success,value=pcall(vise.storage.get,"suppress_vise_controller")
    if success and type(value)=="boolean" then suppress_vise_controller=value end
end

local function hub_emit(p)
    if not events or type(events.emit)~="function" then return false end
    local ok,result=pcall(events.emit,HUB_EVENT,p)
    return ok and result~=false
end
local function hub_key(owner,name) return owner.."|"..name end
local function hub_announce()
    -- Also retain our entry locally if VISE does not echo to the sender.
    hub.entries[hub_key(hub.owner,HUB_NAME)]={owner=hub.owner,name=HUB_NAME,desc=HUB_DESC}
    return hub_emit({kind="add",owner=hub.owner,name=HUB_NAME,desc=HUB_DESC})
end
local function hub_is_host()
    if not hub.active then return false end
    for _,m in pairs(hub.entries) do
        if m.owner<hub.owner then return false end
    end
    return true
end
local function hub_refresh_setting()
    if not menu or not menu.rows or not menu.rows[4] then return end
    local row=menu.rows[4]
    local hosting=hub_is_host()
    row.value=suppress_vise_controller
    row.disabled=not hosting
    local status
    if not hub.active then
        status="Unavailable (UI kit v0.2 required)"
    elseif not hosting then
        local police=false
        for _,m in pairs(hub.entries) do
            if m.owner<hub.owner and m.owner:sub(1,#"!policelights:")=="!policelights:" then police=true end
        end
        status=police and "Managed by Police Lights" or "Managed by another Mods hub host"
    else
        status=suppress_vise_controller and "Suppressed (F7 still available)" or "Enabled (LB+RB / L1+R1)"
    end
    if hosting then
        row.desc="Block only LB+RB / L1+R1 opening the VISE Mods hub. F7 remains available."
    else
        row.desc="Setting is retained for when Prone Mode hosts the shared Mods hub."
    end
    show(5,status)
end
local function set_suppression(v)
    if type(v)~="boolean" or not hub_is_host() then hub_refresh_setting();return end
    suppress_vise_controller=v
    local success,result=pcall(vise.storage.set,"suppress_vise_controller",v)
    if not success or result==false then log("Controller shortcut setting could not be saved") end
    hub_refresh_setting()
end

local function hub_open_prone(external)
    if not hub.menu then return end
    hub.external_open=external==true
    hub.external_back=false
    hub_refresh_setting()
    if type(hub.menu.open)=="function" then hub.menu:open()
    else kit.focus(hub.menu) end
end
local function hub_open()
    if not hub_is_host() then return end
    hub.return_owner=nil
    hub.return_pending=false
    local list={}
    for _,m in pairs(hub.entries) do list[#list+1]=m end
    table.sort(list,function(a,b)
        if a.name==b.name then return a.owner<b.owner end
        return a.name<b.name
    end)
    local rows={}
    for _,m in ipairs(list) do
        local owner,name,desc=m.owner,m.name,m.desc
        rows[#rows+1]=kit.action(name,function()
            if owner==hub.owner then
                hub_open_prone()
            else
                hub.return_owner=owner
                hub.return_pending=false
                if not hub_emit({kind="open",owner=owner,name=name}) then
                    hub.return_owner=nil
                    log("Unable to open "..name.." from the Mods hub.")
                end
            end
        end,{desc=desc or ""})
    end
    local page=kit.page({title="Mods",tabs={{name="Installed",rows=rows}}})
    page:open()
end
local function hub_toggle(from_pad)
    if not hub_is_host() or (from_pad and suppress_vise_controller) then return end
    -- Keyboard and controller can fire in the same tick: one toggle only.
    if hub.toggled==hub.cycle then return end
    hub.toggled=hub.cycle
    hub.return_owner=nil
    hub.return_pending=false
    if kit.busy() then kit.close_all() else hub_open() end
end
local function hub_event(a,b)
    -- Accommodate the payload-only API used by kit v0.2 and event+payload.
    local p=a
    if a==HUB_EVENT then p=b end
    if not hub.active or type(p)~="table" or type(p.owner)~="string" then return end
    if p.kind=="add" and type(p.name)=="string" then
        hub.entries[hub_key(p.owner,p.name)]={owner=p.owner,name=p.name,desc=type(p.desc)=="string" and p.desc or ""}
    elseif p.kind=="bye" then
        if p.owner~=hub.owner then
            for k,m in pairs(hub.entries) do
                if m.owner==p.owner then hub.entries[k]=nil end
            end
            if hub.return_owner==p.owner then
                hub.return_owner=nil
                hub.return_pending=false
            end
        end
    elseif p.kind=="hello" and p.owner~=hub.owner then
        hub_announce()
    elseif p.kind=="open" and p.owner==hub.owner and p.name==HUB_NAME then
        hub_open_prone(true)
    elseif p.kind=="back" and p.owner==hub.return_owner then
        -- The external mod closed. Wait until the kit processes its focus
        -- handoff before showing the Mods list again.
        hub.return_owner=nil
        hub.return_pending=true
    end
end
local function hub_compatible(UI)
    return UI.version=="0.2" and type(UI.open_with)=="function"
        and type(UI.page)=="function" and type(UI.busy)=="function"
        and type(UI.close_all)=="function" and type(UI.mods_key)=="string"
        and type(UI.mods_pad)=="table" and #UI.mods_pad>0
        and events and type(events.on)=="function"
        and type(events.emit)=="function"
end
local function hub_stop()
    if not hub.active then return end
    hub.active=false
    hub.return_owner=nil
    hub.return_pending=false
    hub.external_open=false
    hub.external_back=false
    hub_emit({kind="bye",owner=hub.owner})
end
local function hub_start(UI,menu)
    if not hub_compatible(UI) or type(menu.update)~="function" then return false end
    hub.menu=menu
    local original_update=menu.update
    local ok,err=pcall(function()
        -- Pause:update returns false on ordinary user Back. UI.close_all
        -- (F7, focus transfers and unload) bypasses update. Only relay Back
        -- to an external host on the ordinary close, not a focus transfer.
        menu.update=function(self,dt)
            local keep=original_update(self,dt)
            if keep==false and hub.external_open then hub.external_back=true end
            return keep
        end
        -- Register both stock input bindings. Always sample the pad chord,
        -- but ignore its callback while suppressed. The stock combo latch
        -- therefore also prevents a false press when re-enabled mid-hold.
        UI.open_with(function() hub_toggle(false) end,{key=UI.mods_key})
        UI.open_with(function() hub_toggle(true) end,{pad=UI.mods_pad})
        local token=events.on(HUB_EVENT,hub_event)
        assert(token~=nil and token~=false,"Mods event subscription failed")
        hub.subscribed=true
        hub.active=true
        assert(hub_announce(),"Mods entry announcement failed")
        assert(hub_emit({kind="hello",owner=hub.owner}),"Mods discovery failed")
    end)
    if not ok then
        hub_stop()
        log("Shared hub host unavailable: "..tostring(err))
        return false
    end
    log("Standalone VISE Mods hub host registered; controller shortcut "..(suppress_vise_controller and "suppressed." or "enabled."))
    return true
end
local function hub_before_tick()
    if not hub.active then return end
    hub.cycle=hub.cycle+1
    hub_refresh_setting()
    -- Idempotent add also recovers a late subscriber or overlapping reload.
    if clock>=hub.next_announce then
        hub.next_announce=clock+1
        hub_announce()
    end
end
local function hub_after_tick()
    if hub.active and not kit.busy() and hub.external_open then
        local back=hub.external_back
        hub.external_open=false
        hub.external_back=false
        if back then hub_emit({kind="back",owner=hub.owner}) end
    end
    if hub.active and hub.return_pending and hub_is_host() and not kit.busy() then
        hub.return_pending=false
        hub_open()
    end
end
-- END STANDALONE HUB HOST

do
 local success,UI=pcall(require,"ui_kit")
 if success and type(UI)=="table" then
  local built,err=pcall(function()
   menu=UI.menu("Prone Mode",{
    UI.toggle("Replace Rest with Prone",enabled,set_enabled,{id="replace_rest",desc="Hold Circle/B to toggle native prone. Quick tap is unchanged."}),
    UI.info("Status",names[state]),UI.info("Last transition","None"),
    UI.toggle("Suppress VISE controller hotkeys",suppress_vise_controller,set_suppression,
     {id="suppress_vise_controller",desc="Disable the shared Mods hub controller shortcut only; F7 remains available."}),
    UI.info("Controller shortcut","Checking shared Mods host...")
   },{footer="Hold Circle / B | direct native posture"})
   kit=UI
   if not hub_start(UI,menu) then
    UI.register(HUB_NAME,menu,{desc=HUB_DESC})
   end
   hub_refresh_setting()
  end)
  if not built then hub_stop();log("Could not register Mods page: "..tostring(err));kit=nil;menu=nil end
 end
end
if not ready then set_state("unavailable") end
vise.on_tick(function(dt)
 if type(dt)~="number" or dt~=dt or dt<0 then dt=0 end
 clock=clock+math.min(dt,1)
 if kit then
  local success,err=pcall(function()
   hub_before_tick()
   kit.tick(dt)
   hub_after_tick()
  end)
  if not success then hub_stop();pcall(kit.close_all);log("UI tick stopped: "..tostring(err));kit=nil end
 end
 if ready and clock>=next_send then
  next_send=clock+0.75
  if not send(CONFIG,enabled) then set_state("unavailable")
  elseif clock-last_reply>2.5 then set_state("missing") end
 end
 -- Do not count loading stalls as a long hold.
 if dt>0.3 then reset();was_down=raw_circle();return end
 local success,err=pcall(input,dt)
 if not success then log("Input failed: "..tostring(err));reset();was_down=raw_circle() end
end)
vise.on_unload(function()
 hub_stop()
 send(CONFIG,false)
 if kit then pcall(kit.close_all) end
end)
log("Loaded direct controller version; requested "..(enabled and "ON" or "OFF"))
