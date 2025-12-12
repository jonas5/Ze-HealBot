-- Ashita v4 Shim for Windower Addons
-- This file attempts to map Windower Lua API calls to Ashita v4 API calls.

_G.windower = {}
local windower = _G.windower

-- Ashita dependencies
local ffi = require('ffi')
local C = ffi.C
local chat = ashita.chat
local events = ashita.events
local memory = ashita.memory
local packet = ashita.packet
local settings = ashita.settings

-- Mocking _addon table if not present (handled in main file usually but good to have)
_G._addon = _G._addon or {
    name = 'HealBot',
    version = '1.0',
    author = 'Ported',
    command = 'hb'
}

-- Event Registry
local event_registry = {}

function windower.register_event(event, callback)
    if not event_registry[event] then
        event_registry[event] = {}
    end
    table.insert(event_registry[event], callback)

    -- Map to Ashita events
    if event == 'load' then
        -- Ashita load is implicit or handled via addon.lua execution
        callback()
    elseif event == 'unload' then
        events.register('unload', 'unload_cb_' .. #event_registry[event], callback)
    elseif event == 'addon command' then
        events.register('command', 'command_cb', function(e)
            local args = e.args
            if #args > 0 and args[1]:lower() == _addon.command then
                table.remove(args, 1) -- Remove command prefix
                local cmd = table.remove(args, 1) -- The actual subcommand
                if cmd then
                    callback(cmd, unpack(args))
                else
                    callback('')
                end
                e.blocked = true
            end
        end)
    elseif event == 'incoming chunk' then
        events.register('packet_in', 'packet_in_cb', function(e)
            -- Windower: callback(id, data, modified, injected, blocked)
            -- Ashita: e.id, e.data, e.size, e.blocked
            callback(e.id, e.data, 0, false, e.blocked)
        end)
    elseif event == 'outgoing chunk' then
        events.register('packet_out', 'packet_out_cb', function(e)
            callback(e.id, e.data, 0, false, e.blocked)
        end)
    elseif event == 'prerender' then
        events.register('d3d_present', 'present_cb', function()
            callback()
        end)
    elseif event == 'mouse' then
        events.register('mouse', 'mouse_cb', function(e)
            -- Windower: type (1=left down, 2=left up, 4=right down, 5=right up), x, y, delta, blocked
            -- Ashita: e.id (WM_*), e.x, e.y, e.delta, e.blocked

            local type_map = {
                [513] = 1, -- WM_LBUTTONDOWN
                [514] = 2, -- WM_LBUTTONUP
                [516] = 4, -- WM_RBUTTONDOWN
                [517] = 5  -- WM_RBUTTONUP
            }

            local w_type = type_map[e.id]
            if w_type then
                local ret = callback(w_type, e.x, e.y, e.delta, e.blocked)
                if ret then e.blocked = true end
            end
        end)
    elseif event == 'zone change' then
        -- Ashita doesn't have a direct zone change event in Lua that maps 1:1 easily without packet checks
        -- But typically packet 0x0A or 0x0B handles it.
        -- For now, we stub or rely on packet handling.
    elseif event == 'job change' then
        -- Also packet based usually.
    end

    return #event_registry[event] -- Return ID
end

function windower.unregister_event(id)
    -- Not easily implemented with anonymous functions in Ashita events without tracking IDs better
end

function windower.send_command(cmd)
    -- AshitaCore:GetChatManager():QueueCommand(1, cmd) -- 1 = Client?
    AshitaCore:GetChatManager():QueueCommand(-1, cmd)
end

function windower.add_to_chat(col, msg)
    -- Ashita uses color codes in string, not arg.
    -- Windower color is int (e.g. 204). Ashita expects \x1F + byte color.
    -- Simple mapping or just print
    print(msg)
end

function windower.play_sound(path)
    -- Not implemented
end

function windower.send_ipc_message(msg)
    -- Stub: Ashita doesn't have direct IPC to other addons easily without setup
    -- print("IPC: " .. tostring(msg))
end

-- File System Shim (required by lor_libs)
function windower.file_exists(path)
    return ashita.fs.exists(path)
end

function windower.dir_exists(path)
    return ashita.fs.exists(path) -- Ashita fs.exists works for dirs too?
    -- Or use ffi if needed. Assuming ashita.fs handles both.
end

function windower.create_dir(path)
    ashita.fs.create_directory(path)
end

-- windower.ffxi
windower.ffxi = {}

function windower.ffxi.get_player()
    local player = AshitaCore:GetMemoryManager():GetPlayer()
    if not player then return nil end

    local p = {
        id = player:GetServerId(),
        name = player:GetName(),
        index = player:GetTargetIndex(),
        main_job_id = player:GetMainJob(),
        sub_job_id = player:GetSubJob(),
        -- Map job IDs to names (simplified)
        main_job = res.jobs[player:GetMainJob()] and res.jobs[player:GetMainJob()].ens or 'NON',
        sub_job = res.jobs[player:GetSubJob()] and res.jobs[player:GetSubJob()].ens or 'NON',
        main_job_level = player:GetMainJobLevel(),
        sub_job_level = player:GetSubJobLevel(),
        vitals = {
            hp = player:GetHP(),
            mp = player:GetMP(),
            mpp = player:GetMPP(),
            tp = player:GetTP()
        },
        buffs = {}
    }

    -- Buffs
    local buffs = player:GetBuffs()
    for i = 1, #buffs do
        if buffs[i] ~= -1 and buffs[i] ~= 0 then -- Ashita might return -1 or 0 for empty?
            table.insert(p.buffs, buffs[i])
        end
    end

    -- Position
    local entity = AshitaCore:GetMemoryManager():GetEntity()
    local localEnt = entity:GetLocalPlayer()
    if localEnt then
        p.x = localEnt:GetLocalX()
        p.y = localEnt:GetLocalY()
        p.z = localEnt:GetLocalZ()
    end

    return p
end

function windower.ffxi.get_party()
    local party = AshitaCore:GetMemoryManager():GetParty()
    local pt = {
        party1_count = 0,
        p0 = nil, p1 = nil, p2 = nil, p3 = nil, p4 = nil, p5 = nil
    }

    for i = 0, 5 do
        if party:GetMemberIsActive(i) == 1 then
            pt.party1_count = pt.party1_count + 1
            pt['p'..i] = {
                name = party:GetMemberName(i),
                id = party:GetMemberServerId(i),
                index = party:GetMemberTargetIndex(i),
                hp = party:GetMemberHP(i),
                hpp = party:GetMemberHPP(i),
                mp = party:GetMemberMP(i),
                mpp = party:GetMemberMPP(i),
                tp = party:GetMemberTP(i),
                zone = party:GetMemberZone(i)
            }
        end
    end
    return pt
end

function windower.ffxi.get_mob_by_target(target)
    target = target or 't'
    local entity = AshitaCore:GetMemoryManager():GetEntity()
    local tIndex = 0

    if target == 't' then
        tIndex = AshitaCore:GetMemoryManager():GetTarget():GetTargetIndex(0)
    elseif target == 'me' then
        tIndex = AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0)
    end

    if tIndex == 0 then return nil end

    local ent = entity:GetEntity(tIndex)
    if not ent then return nil end

    return {
        id = ent:GetServerId(),
        index = tIndex,
        name = ent:GetName(),
        hpp = ent:GetHPPercent(),
        x = ent:GetLocalX(),
        y = ent:GetLocalY(),
        z = ent:GetLocalZ(),
        distance = math.sqrt(ent:GetDistance(0)), -- Distance to local player?
        spawn_type = 0, -- Need to determine
        status = ent:GetStatusServer()
    }
end

function windower.ffxi.get_mob_by_id(id)
    local entity = AshitaCore:GetMemoryManager():GetEntity()
    -- Scan loop? Ashita v4 might not have GetEntityByID
    for i = 0, 2303 do
        local ent = entity:GetEntity(i)
        if ent and ent:GetServerId() == id then
            return {
                id = id,
                index = i,
                name = ent:GetName(),
                hpp = ent:GetHPPercent(),
                x = ent:GetLocalX(),
                y = ent:GetLocalY(),
                z = ent:GetLocalZ(),
                status = ent:GetStatusServer(),
                spawn_type = 0 -- TODO
            }
        end
    end
    return nil
end

function windower.ffxi.get_mob_by_name(name)
    local entity = AshitaCore:GetMemoryManager():GetEntity()
    for i = 0, 2303 do
        local ent = entity:GetEntity(i)
        if ent and ent:GetName() == name then
            return {
                id = ent:GetServerId(),
                index = i,
                name = ent:GetName(),
                hpp = ent:GetHPPercent(),
                x = ent:GetLocalX(),
                y = ent:GetLocalY(),
                z = ent:GetLocalZ(),
                status = ent:GetStatusServer(),
                spawn_type = 0 -- TODO
            }
        end
    end
    return nil
end

function windower.ffxi.run(bool)
    -- Stub
end

function windower.ffxi.turn(rad)
    -- Stub
end

function windower.get_windower_settings()
    return { x_res = 1920, y_res = 1080 } -- Mock
end

-- Resources Shim
-- Creating a minimal resource table structure
_G.res = {
    jobs = {
        [1] = {ens='WAR'}, [2]={ens='MNK'}, [3]={ens='WHM'}, [4]={ens='BLM'}, [5]={ens='RDM'}, [6]={ens='THF'},
        [7] = {ens='PLD'}, [8]={ens='DRK'}, [9]={ens='BST'}, [10]={ens='BRD'}, [11]={ens='RNG'}, [12]={ens='SAM'},
        [13]={ens='NIN'}, [14]={ens='DRG'}, [15]={ens='SMN'}, [16]={ens='BLU'}, [17]={ens='COR'}, [18]={ens='PUP'},
        [19]={ens='DNC'}, [20]={ens='SCH'}, [21]={ens='GEO'}, [22]={ens='RUN'}
    },
    spells = {},
    buffs = {},
    job_abilities = {},
    bags = {},
    action_messages = {}
}

-- Helpers to populate resources on demand or mock
local function resource_index(manager_method, name_field, extra_fields)
    return function(t, k)
        if type(k) == 'number' then
            local r = AshitaCore:GetResourceManager()[manager_method](AshitaCore:GetResourceManager(), k)
            if r then
                local obj = { id=k, en=r.Name[0] }
                if extra_fields then extra_fields(obj, r) end
                return obj
            end
        end
        return nil
    end
end

setmetatable(_G.res.spells, {
    __index = resource_index('GetSpellById', 'Name', function(o, r)
        o.cast_time = r.CastTime
        o.recast = r.RecastTime
        o.mp_cost = r.ManaCost
        -- o.type?
    end)
})

setmetatable(_G.res.buffs, {
    __index = resource_index('GetStatusIconById', 'Name') -- Buffs are StatusIcons in Ashita
})

setmetatable(_G.res.job_abilities, {
    __index = resource_index('GetAbilityById', 'Name')
})

-- Add a :with method to tables
local function add_with(t)
    t.with = function(self, key, value)
        -- Ashita resource manager doesn't support easy lookup by name without iteration.
        -- Stubbing for now to prevent crashes, but functionality will be limited.
        return nil
    end
end
add_with(_G.res.spells)
add_with(_G.res.buffs)
add_with(_G.res.job_abilities)

-- Config Shim
package.loaded['config'] = {
    load = function(path, defaults)
        return defaults or {} -- Simplified
    end
}

-- Texts Shim
package.loaded['texts'] = {
    new = function(settings)
        local t = {}
        -- Implement Ashita font object wrapper
        local f = AshitaCore:GetFontManager():Create(tostring(math.random()))
        f:SetVisibility(settings.visible)
        f:SetPositionX(settings.pos.x)
        f:SetPositionY(settings.pos.y)
        f:SetText("")

        function t:text(str)
            f:SetText(str)
        end
        function t:visible(v)
            f:SetVisibility(v)
        end
        function t:show()
            f:SetVisibility(true)
        end
        function t:hide()
            f:SetVisibility(false)
        end
        function t:pos(x, y)
            if x and y then
                f:SetPositionX(x)
                f:SetPositionY(y)
            else
                return f:GetPositionX(), f:GetPositionY()
            end
        end
        function t:destroy()
            -- Ashita delete font
        end
        return t
    end
}

-- Packets Shim (lor_libs)
-- This is critical. HealBot uses `_libs.lor.packets` to parse chunks.
-- We need to mock `_libs` and `lor` with stubs, even if we load real libs later,
-- because some parts of real libs (packets) might not work with our shim.
_G._libs = {
    lor = {
        req = function() end,
        include_addon_name = true,
        settings = {
            load = function(file, defaults) return defaults end,
            save = function() end
        },
        serialization = { encode = function() end, decode = function() end },
        packets = {
            get_action_info = function(id, data)
                -- Parsing action packet (0x28) is HARD to reimplement fully here without code.
                -- We might return a dummy table or try to parse basic info.
                return { actor_id = 0, targets = {} }
            end,
            messages_blacklist = {},
            messages_initiating = {},
            messages_completing = {},
            parse_char_update = function() return {} end
        },
        advutils = {
            tcached = function(n, fn) return fn end,
            scached = function(fn) return fn end
        },
        actor = {
            Actor = {
                new = function()
                    return {
                        update_job = function() end,
                        time_at_pos = function() return 0 end,
                        is_moving = function() return false end,
                        is_acting = function() return false end,
                        action_delay_passed = function() return true end,
                        can_use = function() return true end,
                        ready_to_use = function() return true end,
                        in_casting_range = function() return true end,
                        take_action = function() end,
                        update_status = function() end,
                        buff_active = function() return false end,
                        dist_from = function() return 0 end,
                        move_towards = function() end,
                        send_cmd = function(self, cmd) windower.send_command(cmd) end
                    }
                end
            }
        },
        ffxi = {
            party_member_names = function()
                local p = windower.ffxi.get_party()
                local names = {}
                -- ... populate names
                return { contains = function(s, n) return false end } -- stub
            end,
            target_is_valid = function() return true end,
            get_target = function() return windower.ffxi.get_mob_by_target() end
        },
        resources = _G.res -- Point to our shimmed resources
    }
}
-- Add missing libs references to global if they aren't loaded
_G.lor_settings = _G._libs.lor.settings
_G.serialua = _G._libs.lor.serialization

-- Luau Shim (Table/String extensions)
_G.S = function(t)
    local s = {}
    for _, v in pairs(t) do s[v] = true end
    s.contains = function(self, val) return self[val] == true end
    s.map = function(self, fn) return self end -- stub
    s.union = function(self, other) return self end -- stub
    return s
end
_G.T = function(t)
    return setmetatable(t or {}, {__index = table})
end
_G.L = function(t)
    return setmetatable(t or {}, {__index = table})
end

string.split = function(s, sep)
    local t = {}
    for str in string.gmatch(s, "([^"..sep.."]+)") do
        table.insert(t, str)
    end
    return t
end
string.trim = function(s) return s:match("^%s*(.-)%s*$") end
string.startswith = function(s, prefix) return s:sub(1, #prefix) == prefix end
string.colorize = function(s, a, b) return s end -- Stub colorize
table.contains = function(t, val)
    for _, v in pairs(t) do if v == val then return true end end
    return false
end

-- Packets require stub
package.loaded['packets'] = {
    parse = function(dir, data) return {} end
}

-- Files require stub (if not using lor_utils)
-- package.loaded['files'] = { new = function() return { write = function() end } end }

return windower
