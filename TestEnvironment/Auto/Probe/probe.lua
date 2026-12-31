-- For an explicitly configured disposable Windows test profile only.
-- No network lobby, no account/consent automation, no injected commands.
local config = io.open(ModPath .. "job.txt", "r")
if not config then return end
local nonce, scenario = config:read("*l"), config:read("*l")
config:close()
local jobs = {firestarter="firestarter", framing_frame="framing_frame", nightclub="nightclub"}
if not nonce or not nonce:match("^[a-f0-9]+$") or #nonce~=32
    or (scenario~="menu" and not jobs[scenario]) then return end
PD2TestProbe = PD2TestProbe or {}
local S = PD2TestProbe
if S.nonce ~= nonce then S = {nonce=nonce,scenario=scenario}; PD2TestProbe=S end
local function mark(phase)
    local f=io.open(ModPath.."events.txt","a")
    if f then f:write(nonce.."|"..phase.."\n"); f:close() end
end
local function finish()
    if S.done then return end
    S.done=true
    mark("PASS")
    -- Native quit follows the normal game exit flow.
    if setup and setup.quit then setup:quit() end
end
local function clear_to_start()
    return managers and managers.system_menu and not managers.system_menu:is_active()
        and managers.savefile and not managers.savefile:is_in_loading_sequence()
end
local req=RequiredScript and RequiredScript:lower() or ""
if req=="lib/states/menutitlescreenstate" and not S.title_hook then
    S.title_hook=true
    local old=MenuTitlescreenState.get_start_pressed_controller_index
    function MenuTitlescreenState:get_start_pressed_controller_index(...)
        local index=old(self,...)
        if not S.title_seen then S.title_seen=true; mark("TITLE") end
        if index then S.pressed=true; return index end
        if not S.pressed and managers.system_menu and not managers.system_menu:is_active()
            and self.get_first_keyboard_controller_index then
            index=self:get_first_keyboard_controller_index()
            if index then S.pressed=true; return index end
        end
    end
elseif req=="lib/states/menumainstate" and not S.menu_hook then
    S.menu_hook=true
    Hooks:PostHook(MenuMainState,"update","PD2TestProbe.menu",function(self,t,dt)
        if S.done or S.started then return end
        if not clear_to_start() then S.menu_time=0; return end
        S.menu_time=(S.menu_time or 0)+math.min(dt or 0,1)
        if S.menu_time<5 then return end
        if not S.menu_seen then S.menu_seen=true; mark("MENU") end
        if scenario=="menu" then finish(); return end
        if not (tweak_data and tweak_data.narrative and tweak_data.narrative:job_data(jobs[scenario])) then
            S.started=true; mark("JOB_UNAVAILABLE"); return
        end
        if managers.network:session() then
            S.started=true; mark("SESSION_BUSY"); return
        end
        S.started=true
        mark("START_JOB")
        MenuCallbackHandler:play_single_player()
        MenuCallbackHandler:start_single_player_job({job_id=jobs[scenario],difficulty="normal"})
    end)
elseif req=="lib/states/ingamewaitingforplayers" and not S.wait_hook then
    S.wait_hook=true
    Hooks:PostHook(IngameWaitingForPlayersState,"at_enter","PD2TestProbe.wait",function()
        if Global.game_settings.single_player and managers.job:current_job_id()==jobs[scenario] then
            S.waiting=true; mark("WAITING_STATE")
        end
    end)
elseif req=="lib/managers/menu/missionbriefinggui" and not S.brief_hook then
    S.brief_hook=true
    Hooks:PostHook(MissionBriefingGui,"update","PD2TestProbe.brief",function(self,t,dt)
        if S.done or scenario=="menu" or not S.waiting then return end
        if not Global.game_settings.single_player or managers.job:current_job_id()~=jobs[scenario] then return end
        if not S.brief_seen then S.brief_seen=true; mark("BRIEFING") end
        S.brief_time=(S.brief_time or 0)+math.min(dt or 0,1)
        if S.brief_time>=5 then finish() end
    end)
end
