local probe=arg[1] or "Probe/probe.lua"
local content, events = nil, {}
local native_open=io.open
io.open=function(path,mode)
    if path:match("job.txt$") then
        local line=0; return {read=function() line=line+1; return line==1 and "0123456789abcdef0123456789abcdef" or content end,close=function()end}
    elseif path:match("events.txt$") then
        return {write=function(_,v) events[#events+1]=v end,close=function()end}
    end
    return native_open(path,mode)
end
local function assert_phase(p)
    for _,e in ipairs(events) do if e:find("|"..p.."\n",1,true) then return end end
    error("Missing phase "..p)
end
local function no_phase(p)
    for _,e in ipairs(events) do assert(not e:find("|"..p.."\n",1,true),"Unexpected "..p) end
end
local modal,loading,session,started,quit=false,false,false,0,0
ModPath="Probe/"
Hooks={PostHook=function(_,class,name,id,fn)
    local old=class[name]; class[name]=function(self,...) old(self,...); fn(self,...) end
end}
Global={game_settings={single_player=false}}
managers={
    system_menu={is_active=function()return modal end},
    savefile={is_in_loading_sequence=function()return loading end},
    network={session=function()return session and {} or nil end},
    job={current_job_id=function()return content end}
}
tweak_data={narrative={job_data=function(_,name) return name==content and {} end}}
MenuCallbackHandler={play_single_player=function()Global.game_settings.single_player=true end,start_single_player_job=function(_,d)assert(d.job_id==content and d.difficulty=="normal");started=started+1 end}
setup={quit=function()quit=quit+1 end}
local function hook(path) RequiredScript=path; dofile(probe) end
local function fixture(scenario)
    content=scenario; events={};PD2TestProbe=nil;quit=0;started=0;modal=false;loading=false;session=false
    Global.game_settings.single_player=false
    MenuTitlescreenState={get_start_pressed_controller_index=function()return nil end,get_first_keyboard_controller_index=function()return 1 end}
    MenuMainState={update=function()end};IngameWaitingForPlayersState={at_enter=function()end};MissionBriefingGui={update=function()end}
    hook("lib/states/menutitlescreenstate")
    hook("lib/states/menumainstate")
    hook("lib/states/ingamewaitingforplayers")
    hook("lib/managers/menu/missionbriefinggui")
end
fixture("firestarter")
modal=true;assert(MenuTitlescreenState:get_start_pressed_controller_index()==nil)
modal=false;assert(MenuTitlescreenState:get_start_pressed_controller_index()==1);assert(MenuTitlescreenState:get_start_pressed_controller_index()==nil)
assert_phase("TITLE")
loading=true
for i=1,10 do MenuMainState:update(i,1) end
no_phase("MENU");assert(started==0)
loading=false
for i=1,5 do MenuMainState:update(i,1) end
assert_phase("MENU");assert_phase("START_JOB");assert(started==1)
for i=1,10 do MissionBriefingGui:update(i,1) end
no_phase("PASS")
IngameWaitingForPlayersState:at_enter()
for i=1,4 do MissionBriefingGui:update(i,1) end
assert_phase("WAITING_STATE");assert_phase("BRIEFING");no_phase("PASS")
MissionBriefingGui:update(5,1);assert_phase("PASS");assert(quit==1)
MissionBriefingGui:update(6,1);assert(quit==1)
fixture("menu")
for i=1,5 do MenuMainState:update(i,1) end
assert_phase("PASS");assert(started==0 and quit==1)
fixture("nightclub");session=true
for i=1,5 do MenuMainState:update(i,1) end
assert_phase("SESSION_BUSY");assert(started==0 and quit==0)
fixture("invalid")
for i=1,10 do MenuMainState:update(i,1) end
assert(#events==0 and started==0)
print("PASS: title input, modal/save guards, native offline contract, sustained briefing, menu, busy session, invalid job")
