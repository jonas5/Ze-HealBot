local texts = require('texts')
local ui = {}

ui.settings = {
    pos = {x = 500, y = 100},
    bg = {alpha = 200, red = 0, green = 0, blue = 0, visible = true},
    text = {font = 'Consolas', size = 10, alpha = 255, red = 255, green = 255, blue = 255},
    padding = 5
}

ui.display = nil
ui.visible = false
ui.items = {}

-- Metrics for click detection. Adjust these if the font size changes.
local LINE_HEIGHT = 16
local WIDTH = 250
local HEADER_LINES = 2

function ui.init()
    ui.display = texts.new(ui.settings)

    ui.build_items()
    ui.render()

    -- Register mouse event
    -- storing it in hb._events so it gets cleaned up by HealBot.lua
    hb._events['ui_mouse'] = windower.register_event('mouse', ui.on_mouse)
end

function ui.build_items()
    -- Define items
    ui.items = {
        {
            label = "HealBot Active",
            get = function() return hb.active end,
            toggle = function() windower.send_command('hb '..(hb.active and 'off' or 'on')) end
        },
        {
            label = "Cures",
            get = function() return not settings.disable.cure end,
            toggle = function() windower.send_command('hb '..(settings.disable.cure and 'enable' or 'disable')..' cure') end
        },
        {
            label = "Curagas",
            get = function() return not settings.disable.curaga end,
            toggle = function() windower.send_command('hb '..(settings.disable.curaga and 'enable' or 'disable')..' curaga') end
        },
        {
            label = "Na/Status Removal",
            get = function() return not settings.disable.na end,
            toggle = function() windower.send_command('hb '..(settings.disable.na and 'enable' or 'disable')..' na') end
        },
        {
            label = "Buffs",
            get = function() return not settings.disable.buff end,
            toggle = function() windower.send_command('hb '..(settings.disable.buff and 'enable' or 'disable')..' buff') end
        },
        {
            label = "Debuffs",
            get = function() return not settings.disable.debuff end,
            toggle = function() windower.send_command('hb '..(settings.disable.debuff and 'enable' or 'disable')..' debuff') end
        },
        {
            label = "Weapon Skills",
            get = function() return not settings.disable.ws end,
            toggle = function() windower.send_command('hb '..(settings.disable.ws and 'enable' or 'disable')..' ws') end
        },
         {
            label = "Spamming",
            get = function() return settings.spam.active end,
            toggle = function() windower.send_command('hb spam') end
        },
        {
            label = "Assist",
            get = function() return offense.assist.active end,
            toggle = function() windower.send_command('hb assist') end
        },
        {
            label = "Assist Engage",
            get = function() return offense.assist.engage end,
            toggle = function() windower.send_command('hb assist engage') end
        },
         {
            label = "Assist NoApproach",
            get = function() return offense.assist.noapproach end,
            toggle = function() windower.send_command('hb assist noapproach') end
        },
        {
            label = "Follow",
            get = function() return settings.follow.active end,
            toggle = function() windower.send_command('hb follow') end
        },
        {
            label = "Ignore Trusts",
            get = function() return settings.ignoreTrusts end,
            toggle = function() windower.send_command('hb ignoretrusts') end
        },
        {
            label = "Auto Shadows",
            get = function() return settings.autoshadows end,
            toggle = function() windower.send_command('hb autoshadows') end
        }
    }

    table.insert(ui.items, {
        label = "[Calc Cure Thresholds]",
        get = function() return false end,
        toggle = function() CureUtils.calculate_thresholds(); ui.build_items(); end,
        type = "action"
    })

    if settings.healing.thresholds and settings.healing.thresholds.cure then
        for i, val in ipairs(settings.healing.thresholds.cure) do
             if settings.healing.max.cure and i <= settings.healing.max.cure then
                table.insert(ui.items, {
                    label = "Cure "..i.." Threshold: "..val,
                    get = function() return true end,
                    toggle = function() settings.healing.thresholds.cure[i] = settings.healing.thresholds.cure[i] + 50; ui.build_items(); end,
                    right_click = function() settings.healing.thresholds.cure[i] = settings.healing.thresholds.cure[i] - 50; ui.build_items(); end,
                    type = "value"
                })
             end
        end
    end
end

function ui.toggle()
    ui.visible = not ui.visible
    if ui.visible then
        ui.display:show()
        ui.render()
    else
        ui.display:hide()
    end
end

function ui.render()
    if not ui.visible then return end

    local lines = {}
    table.insert(lines, " HealBot Settings (Type //hb ui to hide)")
    table.insert(lines, string.rep("-", 40))

    for i, item in ipairs(ui.items) do
        local status = ""
        local color = "\\cs(255,255,255)"

        if item.type == "action" then
            status = ""
            color = "\\cs(100,200,255)"
        elseif item.type == "value" then
            status = "[SET] "
            color = "\\cs(200,200,100)"
        else
            status = item.get() and "[ON] " or "[OFF]"
            color = item.get() and "\\cs(50,255,50)" or "\\cs(255,50,50)"
        end
        -- Basic padding
        table.insert(lines, string.format(" %s%s%s\\cr", color, status, item.label))
    end

    ui.display:text(table.concat(lines, "\n"))
end

function ui.on_mouse(type, x, y, delta, blocked)
    if not ui.visible then return false end

    if type == 1 or type == 2 then -- Mouse down (left) or Right down (assuming 2 is right click, wait doc says 4)
         -- Windower mouse event: 1 = left click, 2 = left release, 4 = right click, 5 = right release
         -- Using 1 and 4.
    end

    if type == 1 or type == 4 then
         local pos_x, pos_y = ui.display:pos()

         -- Simple bounds check
         -- Estimating height based on items
         local total_height = (HEADER_LINES + #ui.items) * LINE_HEIGHT + 10 -- +10 for padding

         if x >= pos_x and x <= pos_x + WIDTH and y >= pos_y and y <= pos_y + total_height then
             local rel_y = y - pos_y
             -- Check if header
             local header_height = HEADER_LINES * LINE_HEIGHT
             if rel_y > header_height then
                 local item_index = math.floor((rel_y - header_height) / LINE_HEIGHT) + 1
                 if item_index >= 1 and item_index <= #ui.items then
                     if type == 1 then
                        ui.items[item_index].toggle()
                     elseif type == 4 and ui.items[item_index].right_click then
                        ui.items[item_index].right_click()
                     end
                     -- ui.render() will be called by processCommand usually, but we call it here just in case/for responsiveness if toggle doesn't trigger immediate update
                     windower.send_command('wait 0.1; lua e hb.ui.render()')
                     return true -- Block input
                 end
             end
             return true -- Block input for the whole window
         end
    end
    return false
end

return ui
