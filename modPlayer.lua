

local function drawBargraph(xPos, yPos, length, value, minValue, maxValue, color, backGround, clearRange, filled)
    local function ternary(condition, T, F)
        if condition == true then
            return T
        end
        return F
    end

    --create char table with block characters
    --for half values (1, 3, 5) use either left or right pixel
    --successive calls will "jitter" that pixel to create a smoother gradient
    local randC = math.random(0, 1) > 0.5
    local barChar = nil
    if filled == true then
        --filed bar graph
        barChar = {
            {inv = ternary(randC, true, false), c = ternary(randC, string.char(159), string.char(144))}, --1 value char
            {inv = true, c = string.char(143)}, --2 value char
            {inv = true, c = ternary(randC, string.char(139), string.char(135))}, --3 value
            {inv = true, c = string.char(131)}, --4 value
            {inv = true, c = ternary(randC, string.char(130), string.char(129))}, --5 value
            {inv = true, c = string.char(128)} --6 value
        }
    else
        --single pixel bar graph
        barChar = {
            {inv = ternary(randC, true, false), c = ternary(randC, string.char(159), string.char(144))}, --1 value char
            {inv = true, c = string.char(143)}, --2 value char
            {inv = false, c = ternary(randC, string.char(136), string.char(132))}, --3 value char
            {inv = false, c = string.char(140)}, --4 value char
            {inv = false, c = ternary(randC, string.char(130), string.char(129))}, --5 value
            {inv = false, c = string.char(128)}
        }
    end

    local relativeValue = math.max(0, math.min(1, (value - minValue) / (maxValue - minValue)))
    local barLength = math.floor(relativeValue * length * 6) --bar graph has 6 steps

    if clearRange == true then
        --clear the range of the bar with background color
        term.setBackgroundColor(backGround)
        for p = 0, length - 1 do
            term.setCursorPos(xPos, yPos - p)
            term.write(" ")
        end
    end

    local p = 0
    while barLength > 0 do
        term.setCursorPos(xPos, yPos - p)
        local v = barLength
        if v > 6 then
            v = 6
        elseif v == 6 and filled == false then
            --edge case where bar length is divisible by 6
            term.setTextColor(color)
            term.setBackgroundColor(backGround)
            term.write("_")
            return
        end
        if barChar[v].inv == false then
            term.setTextColor(color)
            term.setBackgroundColor(backGround)
        else
            term.setBackgroundColor(color)
            term.setTextColor(backGround)
        end
        term.write(barChar[v].c)
        barLength = barLength - v
        p = p + 1
    end
end

local libMod = require("libMod")
if success == false then
    print("error: "..err or "no error text")
    return
end
local function drawWaveform()
    local runningAverage = {}
    term.setBackgroundColor(colors.black)
    term.clear()
    while true do
        _, change = os.pullEvent("mod_tick")
        term.setBackgroundColor(colors.black)
        term.setTextColor(colors.white)
        term.setCursorPos(1,1)
        print(string.format("row: %02d pattern: %03d patternIndex: %03d/%03d", change.row, change.pattern, change.patternIndex, mod.info.orderList.length + 1))
        for index, p in ipairs(change.preview) do
            for k,v in ipairs(p.sample) do
                drawBargraph(k + ((index - 1) * 18), 25, 20, v, -128, 127, colors.white, colors.gray, true, false)
            end
        end
        term.setBackgroundColor(colors.black)
        term.setTextColor(colors.white)

        for offset = -10, 10 do
            if offset == 0 then
                term.setTextColor(colors.orange)
            else
                term.setTextColor(colors.gray)
            end
            local pos = change.row + offset
            if pos > 1 and pos <= 64 then
                local pat = mod.pattern.pattern[change.pattern]
                for chn, data in ipairs(pat) do
                    term.setCursorPos(((chn - 1) * 10) + 1, 36 + offset)
                    term.write(data[pos].rawHex)
                end
            else
                for i = 1, mod.info.channels do
                    term.setCursorPos(((i - 1) * 10) + 1, 36 + offset)
                    term.write("        ")
                end
            end
        end
        for index, p in ipairs(change.preview) do
            if runningAverage[index] == nil then
                runningAverage[index] = p.average
            end
            runningAverage[index] = (runningAverage[index] + p.average) / 2
            local val = runningAverage[index]
            local c = colors.green
            if val >= 25 and val < 50 then
                c = colors.lime
            elseif val >= 50 and val < 75 then
                c = colors.yellow
            elseif val >= 75 and val < 100 then
                c = colors.orange
            elseif val >= 100 then
                c = colors.red
            end
            drawBargraph(9 + ((index - 1) * 10), 35, 10, val, 0, 128, c, colors.black, true, true)
        end
    end
end
local function play()
    print(libMod.playMod(mod))
end

local file = nil

if #arg < 1 then
    print("usage:\nlibMod [modFile]")
    print("or drag in your file now...")
    print("press enter to exit")
    while true do
        local event, parameter = os.pullEvent()
        if event == "key" and parameter == keys.enter then
            return -1
        end
        if event == "file_transfer" then
            --file transfer initiated
            --get the first file
            local fileList = parameter.getFiles()
            if #fileList >= 1 then
                file = fileList[1]
                break
            end
        end
    end
else
    file = shell.resolve(arg[1])
end

success, mod, err = libMod.loadMod(file)

if succes == false then
    print("error: "..(err or "no error text"))
    return
end

parallel.waitForAny(drawWaveform, play)
