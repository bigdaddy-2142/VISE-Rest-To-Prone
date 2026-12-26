-- Tests the complete Prone Mode script alongside the Police Lights coordinator
-- against the actual stock UI Kit hub
-- and input-combo code. Supply the unchanged installed VISE library paths.
-- Only Luau type annotations are removed for the Lua 5.4 test runtime.
local function read(path)
    local f=assert(io.open(path,"rb")); local s=f:read("*a"); f:close()
    return (s:gsub("\r\n","\n"))
end
local function between(s,a,b)
    local i=assert(s:find(a,1,true),a)
    local j=assert(s:find(b,i+#a,true),b)
    return s:sub(i,j-1)
end
local function replace(s,a,b)
    local i,j=s:find(a,1,true); assert(i and j,a)
    assert(not s:find(a,j+1,true),a)
    return s:sub(1,i-1)..b..s:sub(j+1)
end
local src=read(os.getenv("VISE_TEST_UI_KIT") or "scripts/lib/ui_kit.luau")
local inp=read(os.getenv("VISE_TEST_UI_INPUT") or "scripts/lib/ui_kit_input.luau")
local input_code=between(inp,"local toggles:","return Input")
input_code=replace(input_code,"local toggles: { [string]: boolean } = {}","local toggles = {}")
input_code=replace(input_code,"function Input.combo(id: string, key: string?, pad: { string }?): boolean","function Input.combo(id,key,pad)")
local hub_code=between(src,'local MODS_EVENT = "vise.ui_kit.mods"',"-- Ready-made HUD pieces:")
local replacements={
    {'local own_mods: { [string]: { target: any, desc: string? } } = {}','local own_mods = {}'},
    {'local all_mods: { [string]: { owner: string, name: string, desc: string? } } = {}','local all_mods = {}'},
    {'local function mods_emit(p: { [string]: any })','local function mods_emit(p)'},
    {'local function sorted_mods(): { { owner: string, name: string, desc: string? } }','local function sorted_mods()'},
    {'local function hosting(): boolean','local function hosting()'},
    {'local first: string? = nil','local first = nil'},
    {'local function open_own(name: string)','local function open_own(name)'},
    {'function UI.mods(): { string }','function UI.mods()'},
    {'function UI.open_mods(): any','function UI.open_mods()'},
    {'function UI.register(name: string, target: any, opts: { [string]: any }?)','function UI.register(name,target,opts)'},
    {'MODS_EVENT, function(p: any)','MODS_EVENT, function(p)'}
}
for _,r in ipairs(replacements) do hub_code=replace(hub_code,r[1],r[2]) end
local binding_code=between(src,"    for _, b in ipairs(bindings) do","    local ok_world, err_world")
local coordinator=between(read(assert(os.getenv("VISE_TEST_POLICE"),"Set VISE_TEST_POLICE")),"-- BEGIN STANDALONE HUB HOST","-- END STANDALONE HUB HOST")
local prone_source=read("scripts/rest-to-prone.luau")
local code=[[
local state={keyboard_on=true,device="keyboard"}
local game_held={}
local function call(fn,...) local ok,v=pcall(fn,...);if ok then return v end end
local Input={}
]]..input_code..[[
local bindings,stack={},{}
local on_all_closed
local closing_all=false
local yield_focus=false
local UI={version="0.2"}
function UI.action(name,fn,opts) return {name=name,fn=fn,opts=opts} end
function UI.focus(page)
    if #stack==0 then
        yield_focus=false
        if not closing_all then focus_request(OWNER) end
    end
    table.insert(stack,page)
    opened=opened+1
end
function UI.page(o)
    return {title=o.title,rows=o.tabs[1].rows,open=function(self) UI.focus(self) end,
        update=function(self,dt) return false end}
end
function UI.menu(title,rows)
    local page=UI.page({title=title,tabs={{rows=rows}}})
    prone_menu=page
    return page
end
function UI.toggle(label,value,cb,opts)
    local row=opts or {}
    row.label,row.value,row.on_change=label,value,cb
    return row
end
function UI.info(label,text) return {label=label,text=text} end
function UI.close_all()
    closing_all=true
    stack={}
    if on_all_closed then on_all_closed() end
    closing_all=false
    closed=closed+1
end
function UI.busy() return #stack>0 end
function UI.current() return stack[#stack] end
function UI.user_back()
    local top=stack[#stack]
    assert(top and top:update(0.016)==false)
    table.remove(stack)
    if #stack==0 and on_all_closed then on_all_closed() end
end
function UI.request_yield() yield_focus=true end
function UI.open_with(target,opts)
    table.insert(bindings,{id="bind"..tostring(#bindings+1),key=opts.key,pad=opts.pad,target=target})
end
function UI.toggle_open() error("unexpected non-function binding") end
]]..hub_code..[[
function UI.run()
    if yield_focus then
        yield_focus=false
        if #stack>0 then UI.close_all() end
    end
]]..binding_code..[[
end
UI.tick=UI.run
function UI.game_raw(k,fn) game_held["raw:"..k]=fn end
function UI.device() return state.device end
local kit,event_api=UI,vise.events
local cfg={suppress_vise_controller=true}
local clock=0
local log=vise.log
]]..coordinator..[[
function UI.start_police()
    return hub_start(UI,UI.page({title="Police Lights",tabs={{rows={}}}}))
end
function UI.set_suppress(v) cfg.suppress_vise_controller=v end
function UI.run_police() clock=clock+0.1;hub_before_tick();UI.run();hub_after_tick() end
function UI.stop_police() hub_stop() end
function UI.host_active() return hub_is_host() end
return UI
]]
-- Run both with and without sender echo.
local function scenario(echo)
    local subs,keys,pad,active,envs={},{},{},{},{}
    local function emit(sender,name,p)
        local n=0
        for _,h in ipairs(subs[name] or {}) do
            if active[h.id] and (echo or sender~=h.id) then h.cb(p);n=n+1 end
        end
        return n
    end
    local function create(id)
        active[id]=true
        local env={OWNER=id,opened=0,closed=0,custom=0,unloads={},store={}}
        envs[id]=env
        env.focus_request=function(sender)
            for other,e in pairs(envs) do
                if sender~=other and active[other] then e.UI.request_yield() end
            end
        end
        env.vise={
            log=function(s)
                if s:find("failed",1,true) or s:find("unavailable",1,true) or s:find("stopped",1,true) then error(s) end
            end,
            storage={get=function(k) return env.store[k] end,set=function(k,v)env.store[k]=v;return true end},
            on_tick=function(cb)env.prone_tick=cb end,
            input={is_down=function(k) return keys[k]==true end,pad_is_down=function(k) return pad[k]==true end},
            events={
                on=function(name,cb) subs[name]=subs[name] or {};table.insert(subs[name],{id=id,cb=cb});return #subs[name] end,
                emit=function(name,p) return emit(id,name,p) end,
            },
            on_unload=function(cb) table.insert(env.unloads,cb) end
        }
        setmetatable(env,{__index=_G})
        env.UI=assert(load(code,"@"..id,"t",env))()
        env.require=function(name)assert(name=="ui_kit");return env.UI end
        return env
    end
    local function register(e,name)
        e.UI.register(name,function() e.UI.page({title=name,tabs={{rows={}}}}):open() end)
    end
    local function run(...)
        for _,e in ipairs({...}) do
            if active[e.OWNER] then
                if e.police then e.UI.run_police() elseif e.prone_tick then e.prone_tick(.1) else e.UI.run() end
            end
        end
    end
    local function release(...) keys={};pad={};run(...) end
    local function assertpage(e,title)
        assert(e.UI.current() and e.UI.current().title==title,"expected "..title.." in "..e.OWNER)
    end
    local function choose(e,name)
        local found=0
        for _,r in ipairs(assert(e.UI.current()).rows) do
            if r.name==name then r.fn();found=found+1 end
        end
        assert(found==1,"expected exactly one row: "..name)
    end
    local a=create("table: A")
    register(a,"Other A")
    local function install_prone(id,saved)
        local r=create(id)
        r.store.suppress_vise_controller=saved
        assert(load(prone_source,"@rest-to-prone.luau","t",r))()
        assert(r.prone_menu and r.prone_menu.rows[4].label=="Suppress VISE controller hotkeys")
        return r
    end
    local pr=install_prone("table: Prone")
    run(a,pr)
    assert(#a.UI.mods()==2 and pr.prone_menu.rows[4].value==true and not pr.prone_menu.rows[4].disabled)
    pad={LB=true,RB=true};run(a,pr);assert(not a.UI.busy() and not pr.UI.busy())
    keys.F7=true;run(a,pr);assertpage(pr,"Mods")
    assert(#pr.UI.current().rows==2)
    choose(pr,"Prone Mode");assertpage(pr,"Prone Mode")
    pr.UI.user_back();assertpage(pr,"Mods")
    choose(pr,"Other A");run(a,pr);assertpage(a,"Other A");assert(not pr.UI.busy())
    a.UI.user_back();run(pr,a);assertpage(pr,"Mods")
    keys.F7=false;run(a,pr);keys.F7=true;run(a,pr);assert(not pr.UI.busy())
    keys.F7=false;run(a,pr)
    -- Enabling the shortcut while it is held must not open the menu.
    pr.prone_menu.rows[4].on_change(false)
    assert(pr.store.suppress_vise_controller==false)
    run(a,pr);assert(not pr.UI.busy())
    release(a,pr);pad={LB=true,RB=true};run(a,pr);assertpage(pr,"Mods")
    run(a,pr);assertpage(pr,"Mods")
    release(a,pr);keys.F7=true;pad={LB=true,RB=true};run(a,pr);assert(not pr.UI.busy())
    release(a,pr)
    -- Police joins later, takes precedence and remains the sole host.
    local p=create("table: P");p.police=true;assert(p.UI.start_police())
    run(a,pr,p)
    assert(p.UI.host_active() and #a.UI.mods()==3)
    assert(pr.prone_menu.rows[4].disabled and pr.prone_menu.rows[5].text=="Managed by Police Lights")
    pad={LB=true,RB=true};run(a,pr,p);assert(not a.UI.busy() and not pr.UI.busy() and not p.UI.busy())
    release(a,pr,p)
    keys.F7=true;run(a,pr,p);assertpage(p,"Mods");assert(not pr.UI.busy())
    assert(#p.UI.current().rows==3)
    choose(p,"Prone Mode");run(a,pr,p);assertpage(pr,"Prone Mode");assert(not p.UI.busy())
    pr.UI.user_back();run(pr,p,a);assertpage(p,"Mods")
    choose(p,"Prone Mode");run(a,pr,p);assertpage(pr,"Prone Mode")
    release(a,pr,p);keys.F7=true;run(a,pr,p);run(a,pr,p);assertpage(p,"Mods");assert(not pr.UI.busy())
    release(a,pr,p);keys.F7=true;run(a,pr,p);assert(not p.UI.busy());release(a,pr,p)
    -- Unrelated controller binds continue working.
    a.UI.open_with(function() a.custom=a.custom+1 end,{pad={"RB","DPAD_LEFT"}})
    pad={RB=true,DPAD_LEFT=true};run(a,pr,p);assert(a.custom==1 and not p.UI.busy())
    release(a,pr,p)
    -- Removing Police leaves Prone hosting; its stored preference resumes.
    p.UI.stop_police();active[p.OWNER]=false;run(a,pr)
    assert(not pr.prone_menu.rows[4].disabled and pr.prone_menu.rows[4].value==false)
    pad={LB=true,RB=true};run(a,pr);assertpage(pr,"Mods")
    release(a,pr);keys.F7=true;run(a,pr);assert(not pr.UI.busy());release(a,pr)
    -- Raw game-control path and suppression; no keyboard or pad lockout.
    pr.prone_menu.rows[4].on_change(true)
    local raw=false
    for _,e in ipairs({a,pr}) do
        e.UI.game_raw("LB",function()return raw end)
        e.UI.game_raw("RB",function()return raw end)
    end
    raw=true;run(a,pr);assert(not pr.UI.busy() and not a.UI.busy())
    pr.prone_menu.rows[4].on_change(false);run(a,pr);assert(not pr.UI.busy())
    raw=false;run(a,pr);raw=true;run(a,pr);assertpage(pr,"Mods")
    raw=false;run(a,pr);keys.F7=true;run(a,pr);assert(not pr.UI.busy());release(a,pr)
    -- Remove Prone entirely; restore stock host and original shortcut.
    for _,fn in ipairs(pr.unloads) do fn() end
    active[pr.OWNER]=false
    assert(#a.UI.mods()==1)
    pad={LB=true,RB=true};run(a);assertpage(a,"Mods")
    release(a);keys.F7=true;run(a);assert(not a.UI.busy());release(a)
    -- Reverse load order; persisted OFF in Prone and no duplicate entries.
    local q=create("table: Q");q.police=true;assert(q.UI.start_police())
    local r=install_prone("table: Prone2",false)
    run(a,q,r);assert(r.prone_menu.rows[4].disabled and r.prone_menu.rows[4].value==false)
    keys.F7=true;run(a,q,r);assertpage(q,"Mods");assert(#q.UI.current().rows==3)
    choose(q,"Prone Mode");run(a,q,r);assertpage(r,"Prone Mode")
    r.UI.user_back();run(a,r,q);assertpage(q,"Mods")
    q.UI.stop_police()
    for _,fn in ipairs(r.unloads) do fn() end
    active[r.OWNER]=false;active[q.OWNER]=false
    local bad=create("table: unsupported");bad.UI.version="0.3"
    assert(load(prone_source,"@rest-to-prone.luau","t",bad))()
    assert(bad.prone_menu.rows[4].disabled and bad.prone_menu.rows[5].text:find("Unavailable",1,true))

end
scenario(true)
scenario(false)
print("PASS: Prone plus stock VISE v0.2 hub and input, Police coexistence in both load orders, F7, controller suppression, held-release latch, raw game controls, simultaneous input, Back and focus handoff, storage, removal, no-echo events, unsupported kit guard.")
