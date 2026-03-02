--library to play proTracker mod files in computercraft
--requires CC: tweaked for speaker
--current issues:
--  *   on "real computer" in minecraft 8 channel mods (only tested 4 and 8) chugg
--      in craftos-pc they work properly
--      TODO: improve speed when rewriting for tick rate issue
--      UPDATE: slight improvement by reducing meta table access in hot calculate loop
--      By inlining sample read and sample point advancing some speed might be gained
--  *   15 sample mods might break (havent tested yet) as it seems the sample descriptor doesnt have a finetune value
--      TODO: test and if needed change getInfo
--planed features:
--  *   support for XM tracker modules
--      would open up a lot more modules to be played
--      speed needs to be improved as XM mods have a lot more channels
--  *   support for IT tracker modules
--      shouldnt be much harder then PT tracker modules


local function debugPrint(text)
    text = text or ""
    print("[debug]:"..text)
end
--convert a string to a table of bytes
local function string2table(str)
if str == nil then
    return nil
    end
    local t = {}
    for i = 1, #str do
        t[i] = string.byte(string.sub(str, i, i))
    end
    return t
end
--copy a table...why is this not a build in thing
local function copy(o)
    if o == nil then
        return nil
    end
    if type(o) ~= "table" then
        return o
    end
    local c = {}
    for k, v in pairs(o) do
        --recursivly copy all elements
        c[k] = copy(v)
    end
    return c
end
--known sample tags, xxCH and xxCN handled seperatly
local tags = {
    {tag = "M.K.", channels = 4, source = "standard"}, --standard 4 channel
    {tag = "M!K!", channels = 4, source = "proTracker"}, --proTracker with more then 64 patterns
    {tag = "6CHN", channels = 6, source = "standard"}, --standard 6 channel
    {tag = "8CHN", channels = 8, source = "standard"}, --standard 8 cahnnel
    {tag = "CD81", channels = 8, source = "Oktalyzer"}, --8 channel mod from Oktalyzer (Atari ST)
    {tag = "OKTA", channels = 8, source = "Oktalyzer"}, --same as above
    {tag = "OCTA", channels = 8, source = "OctaMED"}, --same as above or maybe OctaMED
    {tag = "2CHN", channels = 2, source = "FastTracker"}, --FastTracker 2 channel mod
    {tag = "TDZ1", channels = 1, source = "TakeTracker"}, --maybe TakeTracker 1 channel mod
    {tag = "TDZ2", channels = 2, source = "TakeTracker"}, --same but 2 channels
    {tag = "TDZ3", channels = 3, source = "TakeTracker"}, --same but 3 channels
    {tag = "5CHN", channels = 5, source = "TakeTracker"}, --same but with 5 channels
    {tag = "7CHN", channels = 7, source = "TakeTracker"}, --same but with 7 channels
    {tag = "9CHN", channels = 9, source = "TakeTracker"}, --same but with 9? channels (wiki says 8, typo?) 
    {tag = "FLT4", channels = 4, source = "StarTrekker"}, --StarTrekker 4 channel mod
    {tag = "FLT8", channels = 8, source = "StarTrekker"}, --StarTrekker 8 channel mod
    {tag = "M&K!", channels = 4, source = "extra rare"}  --weird tag only sighted once in echobea3.mod...
}    
local function decodeSampleTag(tag)
    tag = tag or "    "
    for i, v in ipairs(tags) do
        if tag == v.tag then
            return true, v.channels, v.source
        end
    end
    if tag[3] == "C" and (tag[4] == "H" or tag[4] == "N") then
        --first two bytes is channel number
        local channels = tonumber(string.sub(tag, 1, 2))
        --number of channels should be between 1 and 32 inclusive
        if channels > 0 and channels <= 32 then
            return true, channels, (tag[4] == "H" and "FastTracker" or "TakeTracker")
        elseif channels > 32 then
            --common max number of channels for PC trackers are 32
            --there shouldnt be any mods with more then 32
            return false, 0, "to many channels!"
        end
    end
    return false, 0, "not a valid tag"
end
local function isPrintable(data)
    if type(data) == "string" then
        data = string2table(data)
    end
    for _, v in pairs(data) do
        if (v < 32 or v >= 127) and v ~= 0 then
            return false
        end
    end
    return true
end
--unpack a big endian word (2 bytes) to a number
local function word2num(data)
    if data == nil or #data < 2 then
        return 0
    end
    if type(data) == "string" then
        data = string2table(data)
    end
    return (data[1] * 256) + data[2]
end
--get information on mod file
local function getInfo(fileHandle)
    if fileHandle == nil then
        return false, nil, "no filehandle given"
    end
    local modData = {}
    --first test if the first 20 bytes are printable or NULL
    --those being the mod titel
    fileHandle.seek("set", 0)
    local titel = fileHandle.read(20)
    if isPrintable(titel) == false then
        return false, nil, "not a mod"
    end
    print("mod titel:"..titel)
    modData["titel"] = titel
    --get tag at $438/1080dec
    fileHandle.seek("set", 1080)
    local sampleTag = fileHandle.read(4)
    local sampleCount = 0
    if isPrintable(sampleTag) == false then
        --this is an old 15 sample mod
        modData["samples"] = 15
        modData["channels"] = 4
        modData["source"] = "old"
        sampleCount = 15
    else
        local isTag, channels, source = decodeSampleTag(sampleTag)
        if isTag == true then
            modData["samples"] = 31
            modData["channels"] = channels
            modData["source"] = source
            sampleCount = 31
        else
            return false, nil, "unknown sample tag"
        end
    end
    --get sample info
    modData["sample"] = {}
    fileHandle.seek("set", 20) --beginning of samples
    for sampleIndex = 1, sampleCount do
        local sampleName = fileHandle.read(22)
        local sampleLength = word2num(fileHandle.read(2)) * 2 --stored in words
        local sampleFinetune = fileHandle.read()
        local sampleVolume = fileHandle.read()
        local sampleLoopStart = word2num(fileHandle.read(2)) * 2 --stored in words
        local sampleLoopLength = word2num(fileHandle.read(2))
        if sampleLoopLength > 1 then
            --loop length is actually stored in words but is set to 1 if no looping should occour
            --to not break only multiply by 2 for byte length if not 1
            sampleLoopLength = sampleLoopLength * 2
        end
        modData["sample"][sampleIndex] = {
            name = sampleName,
            length = sampleLength,
            finetune = sampleFinetune,
            volume = sampleVolume,
            loopStart = sampleLoopStart,
            loopLength = sampleLoopLength
        }
    end
    --get orderlist info
    local orderListLength = fileHandle.read()
    local orderListRp = fileHandle.read() --restart point or finger print
    local orderList = string2table(fileHandle.read(128))
    local restartPoint = 1
    if orderListRp == 0x78 then
        modData["source"] = "SoundTracker"
    elseif orderListRp == 0x7f then
        modData["source"] = "ProTracker"
    else
        --actually a restart point
        modData["source"] = "NoiseTracker"
        restartPoint = orderListRp + 1 --because lua is 1 indexed...
    end
    local patternCount = 0
    for _, v in pairs(orderList) do
        if v > patternCount then
            patternCount = v
        end
    end
    modData["patternCount"] = patternCount
    modData["orderList"] = {
        length = orderListLength,
        restartPoint = restartPoint,
        list = orderList
    }
    return true, modData     
end
--calculate the offset of the pattern section from the beginning of the file
local function getPatternSection(info)
    if info == nil then
        return false, nil, "no info structure given"
    end
    if type(info) ~= "table" then
        return false, nil, "expected info structure"
    end
    if type(info["samples"]) ~= "number" then
        return false, nil, "incomplete info structure"
    end

    local bytesPerSample = 30
    local staticOffset = 154

    return true, staticOffset + (bytesPerSample * info["samples"])
end
--calculate the offset of the sample section from the beginning of the file
local function getSampleSection(info)
    if info == nil then
        return false, nil, "no info structure given"
    end
    if type(info) ~= "table" then
        return false, nil, "expected info structure"
    end
    if type(info["channels"]) ~= "number" or type(info["patternCount"]) ~= "number" then
        return false, nil, "incomplete info structure"
    end

    local success, patternOffset, err = getPatternSection(info)
    if success == false then
        return false, nil, err
    end

    local bytesPerCell = 4
    local rows = 64
    local patternSectionLength = bytesPerCell * info["channels"] * rows * (info["patternCount"] + 1)

    return true, patternOffset + patternSectionLength
end
--decode the cell data of the pattern table
local function decodeCell(cell)
    --a cell should always be 4 bytes long
    if #cell < 4 then
        return nil
    end
    local cellT = string2table(cell)

    local sample = bit.bor(bit.band(cellT[1], 0xf0), bit.blogic_rshift(bit.band(cellT[3], 0xf0), 4))
    local period = (bit.band(cellT[1], 0x0f) * 256) + cellT[2]
    local effect = bit.band(cellT[3], 0x0f)
    local param1 = bit.blogic_rshift(bit.band(cellT[4], 0xf0), 4)
    local param2 = bit.band(cellT[4], 0x0f)
    return sample, period, effect, param1, param2
end
--get the pattern data of a mod file
local function getPatterns(fileHandle, info)
    if fileHandle == nil then
        return false, nil, "no filehandle given"
    end
    if type(info) ~= "table" then
        return false, nil, "no info structure given"
    end
    if type(info["channels"]) ~= "number" or type(info["patternCount"]) ~= "number" then
        return false, nil, "incomplete info structure"
    end
    local success, offset, err = getPatternSection(info)
    if success == false then
        return false, nil, "getPatternSection:"..(err or "no error text")
    end
    print("pattern section offset:"..tostring(offset))
    local pattern = {}
    pattern["length"] = info["patternCount"]
    pattern["pattern"] = {}

    fileHandle.seek("set", offset)
    for pat = 1, info["patternCount"] + 1 do
        pattern["pattern"][pat] = {}
        for row = 1, 64 do
           for chn = 1, info.channels do
               local cell = fileHandle.read(4)
               local sample, period, effect, param1, param2 = decodeCell(cell)
               if sample == nil then
                   return false, nil, "decodeCell returned nil"
                end
                local rawT = string2table(cell)
                local rawHex = string.format("%02x%02x%02x%02x",rawT[1], rawT[2], rawT[3], rawT[4])
                if pattern["pattern"][pat][chn] == nil then
                    --hacky fix because structure is weird from initial (wrong) idea on how to load pattern data
                    --dont trust code you wrote tired
                    --to cumbersome to change now...
                    pattern["pattern"][pat][chn] = {}
                end
                pattern["pattern"][pat][chn][row] = {
                    raw = cell,
                    rawHex = rawHex,
                    sample = sample,
                    period = period,
                    effect = effect,
                    param1 = param1,
                    param2 = param2
                }
            end
        end
    end
    return true, pattern
end
--convert a sample string to signed sample data
local function convertSample(rawSample)
    if rawSample == nil then
        return false, nil
    end
    rawSample = string2table(rawSample)
    local sample = {}
    for key, s in ipairs(rawSample) do
        s = math.max(0, math.min(s, 255)) --clamp to between 0 and 255
        --convert to signed number
        if s > 127 then
            s = s - 256
        end
        table.insert(sample, s)
    end
    return true, sample
end
local function getSamples(fileHandle, info)
    if fileHandle == nil then
        return false, nil, "no filehandle given"
    end
    if type(info) ~= "table" then
        return false, nil, "no info structure given"
    end
    if type(info["samples"]) ~= "number" and type(info["sample"]) ~= "table" then
        return false, nil, "incomplete info structure"
    end
    if #info["sample"] ~= info["samples"] then
        return false, nil, "sample count missmatch"
    end

    --seek to sample section
    local success, sampleOffset, err = getSampleSection(info)
    if success == false then
        return false, nil, "getSampleSection:"..(err or "no error text")
    end
    fileHandle.seek("set", sampleOffset)

    local sampleData = {}
    for sampleIndex = 1, info["samples"] do
        --read in sample
        local sampleLength = info.sample[sampleIndex].length
        debugPrint("loading sample "..sampleIndex.." l:"..sampleLength)
        if sampleLength > 0 then
            local sampleRaw = fileHandle.read(sampleLength)
            if sampleRaw == nil then
                return false, nil, "could not load sample"
            end
            if #sampleRaw ~= sampleLength then
                return false, nil, "end of file to soon, not enough sample data"
            end
            local success, sample = convertSample(sampleRaw)
            if success == false then
                return false, nil, "could not convert sample"
            end
            sampleData[sampleIndex] = sample
        else
            sampleData[sampleIndex] = {0}
        end
    end
    return true, sampleData
end
--core function to load a mod file
local function loadMod(file)
    if type(file) == "nil" then
        return false, nil, "no file given"
    end
    local modHandle = nil
    if type(file) == "string" then
        --file is a path
        if fs.exists(file) == false then
            return false, nil, "file not found"
        end
        if fs.isDir(file) == true then
            return false, nil, "file is directory"
        end
        modHandle = fs.open(file, "rb")
        debugPrint("loading mod "..file)
    elseif type(file) == "table" then
        if file.read ~= nil and file.seek ~= nil then
            --file is a file handle
            if type(file.read()) == "number" then
                --file is opened in binary mode
                modHandle = file
            else
                --file is not opened in binary mode
                return false, nil, "file is not in binary mode"
            end
        else
            return false, nil, "file handle missing operations"
        end
        debugPrint("loading mod from fileHandle")
    else
        return false, nil, "file is incompatible type"
    end
    if modHandle == nil then
        return false, nil, "could not open file"
    end

    local module = {}

    --load mod info
    local success, info, err = getInfo(modHandle)
    if success == false then
        debugPrint("failed to load mod@info: "..(err or "no error text"))
        return false, nil, "getInfo:" .. (err or "no error text")
    end
    module["info"] = info
    --load mod patterns
    local success, pattern, err = getPatterns(modHandle, info)
    if success == false then
        debugPrint("failed to load mod@patterns: "..(err or "no error text"))
        return false, nil, "getPatterns:" .. (err or "no error text")
    end
    module["pattern"] = pattern
    --load sample data
    local success, sampleData, err = getSamples(modHandle, info)
    if success == false then
        debugPrint("failed to load mod@samples: "..(err or "no error text"))
        return false, nil, "getSamples:" .. (err or "no error text")
    end
    module["sampleData"] = sampleData
    
    if type(file) == "string" then
        --if this function opened the file handle then close it
        --otherwise leave it opened for the calling function
        modHandle.close()
    end
    debugPrint("finished loading mod")
    return true, module
end
local function getModulationValue(waveform, state)
    state = state or 0
    waveform = waveform or 0
    if waveform == 0 then
        --sine
        return math.sin((state / 63) * 2 * math.pi)
    elseif waveform == 1 then
        --downward saw
        return (32 - state) / 32
    elseif waveform == 2 then
        --square wave
        if state >= 31 then
            return -1
        else
            return 1
        end
    else
        --random
        return math.random(-1, 1)
    end
end
local config = {
    clock = 7090000 / 2, --clock frequency of Amiga (7.09Mhz PAL, 7.16Mhz NTSC)
    rasterRate = 50, --raster frequency of Amiga for old TPR values (50 PAL, 60NTSC)
    periodMin = 113, --limits for real Amiga, newer mods might go beyond these values
    periodMax = 856,
    sampleRate = 48000, --sample rate of speaker
    minimumBufferSize = 1, --minimum sample buffer size before playAudio is called
    loop = false,
    startPaused = false
}
local channelTemplate = {
    audio = {
        sample = 0,
        pos = 0,
        delta = 0,
        volume = 0,
        paning = 128, --for fastracker stereo extension. not used as of now
        startingOffset = 0,
        period = 0,
        finetune = 0,
        arpegio = 0,
        tremolo = 0,
        vibrato = 0
    },
    effect = {
        arpegioA = 0,
        arpegioB = 0,
        periodSlide = 0,
        slideNoteTarget = 0,
        slideNoteCurrent = 0,
        slideNoteRate = 0,
        vibratoWaveform = 0,
        vibratoWaveformRestart = true,
        vibratoSpeed = 0,
        vibratoDepth = 0,
        tremoloWaveform = 0,
        tremoloWaveformRestart = true,
        tremoloSpeed = 0,
        tremoloDepth = 0,
        volumeSlide = 0,
        loopbackPoint = 0,
        loopbackCounter = 0,
        retrigger = 0,
    },
    state = {
        arpegio = -1,
        slideNote = false,
        vibrato = -1,
        tremolo = -1,
        retriggerCounter = -1,
        noteCut = -1,
        glissando = false
    },
    effectMemory = {
        slideNoteRate = 0,
        vibratoSpeed = 0,
        vibratoDepth = 0,
        tremoloSpeed = 0,
        tremoloDepth = 0,
    },
    delay = {
        noteDelay = 0,
        rowDelay = -1
    }
}
--read a byte of sample data
local function readSample(module, sample, position)
    position = math.floor(position)
    if sample == 0 then
        --no sample selected
        return 0
    end
    if position == -1 then
        --sample playback has ended
        return 0
    end
    local smp = module.info.sample[sample]
    if smp == nil then
        return 0
    end
    local sampleLength = smp.length
    local sampleLoopStart = smp.loopStart
    local sampleLoopLength = smp.loopLength

    if position > sampleLength then
        if sampleLoopLength > 1 then
            --looping sample
            position = (position - sampleLength) + sampleLoopStart
            if position > sampleLength then
                --still overshot, must be an error
                position = sampleLength
            end
        else
            --overshot the sample
            position = sampleLength
        end
    end
    if position < 1 then
        --undershot the sample
        return 0
    end
    return module.sampleData[sample][position]
end
--advance the samplepoint based on sample info
local function advanceSamplepoint(module, sample, position, delta)
    sample = sample or 0
    position = position or 0
    if module.sampleData[sample] == nil then
        return -1
    end
    if module.info.sample[sample] == nil then
        return -1
    end
    if position < 0 then
        --position smaller 0 means sample is done playing
        return -1
    end

    local sampleLength = module.info.sample[sample].length
    local sampleLoopLength = module.info.sample[sample].loopLength

    position = position + delta

    if sampleLoopLength > 1 then
        --looping sample
        if position > (sampleLength + sampleLoopLength) then
            position = sampleLength
        end
    else
        --straight shot
        if position > sampleLength then
            position = -1
        end
    end
    return position
end
--calculate period factor change from semitone
local function semi2periodFactor(semi)
    return math.pow(2, -(semi / 12))
end
local function bpm2tpr(module, bpm)
    if module.info.channels > 4 then
        return config.rasterRate / ((bpm * 8) / 60) --seems to be 8 for FastTracker 8 channel mods...
    else
        return config.rasterRate / ((bpm * 4) / 60) --by convention 4 rows are 1 beat... for reasons...
    end
end
--calculate a tick for a channel
local function channelTick(channel, module, cell, currentRow, tick)
    local jumpTarget = -1 --gets returned by the function, is non -1 when effects jump
    local rowTarget = -1 --same
    local newRate = -1 --get returned by function, is non -1 when a bpm change occours
    if channel == nil or cell == nil then
        return
    end

    if tick == 0 then
        channel.state.noteCut = -1
        channel.delay.noteDelay = 0
        if cell.effect ~= 0x0E or cell.param1 ~= 0x09 then
            channel.state.retriggerCounter = -1
        end
    end

    --only continue processing if no noteDelay is active or if the delay matches the current tick
    if channel.delay.noteDelay > 0 and channel.delay.noteDelay > tick then
        return -1, -1, -1
    end

    --reset channel state if new sample is selected and no delay effect
    if cell.sample > 0 then
        if (cell.effect ~= 0x0E and tick == 0) or (cell.effect == 0x0E and cell.param1 == 0x0D and cell.param2 == tick) then
            --if no delay effect or if the delay matches the current tick (zero tick)
            channel.state = copy(channelTemplate.state)
            channel.audio.startingOffset = 0 --reset starting offset
            channel.audio.volume = module.info.sample[cell.sample].volume
            channel.audio.finetune = module.info.sample[cell.sample].finetune
            channel.state.noteCut = -1
            channel.audio.sample = cell.sample
        end
    end
    if cell.period > 0 then
        if (cell.effect ~= 0x0E and tick == 0) or (cell.effect == 0x0E and cell.param1 == 0x0D and cell.param2 == tick) then
            channel.state.arpegio = -1
            channel.state.noteCut = -1
            --channel.volume = module.info.sample[channel.audio.sample].volume
            --channel.audio.finetune = module.info.sample[channel.audio.sample].finetune
            channel.state.retriggerCounter = -1
        end
    end
    --reset certain states
    channel.effect.periodSlide = 0
    --channel.effect.vibratoDepth = 0 --not shure if vibrato and tremolo latch or are only active when effect is set
    --channel.effect.tremoloDepth = 0
    channel.effect.volumeSlide = 0

    --handle effects
    local param1 = cell.param1
    local param2 = cell.param2
    if cell.effect == 0x00 then
        --arpegio
        if (param1 > 0 or param2 > 0) and tick == 0 then
            channel.effect.arpegioA = param1
            channel.effect.arpegioB = param2
            if param1 > 0 or param2 > 0 then
                --if any arpegio value is defined start arpegio state
                channel.state.arpegio = 0
            else
                --if none then stop arpegio
                channel.state.arpegio = -1
            end
        end
    elseif cell.effect == 0x01 then
        --slide up (-period) every non zero tick (first tick or delay)
        if tick > channel.delay.noteDelay then
            local combined = (param1 * 16) + param2
            channel.effect.periodSlide = -combined
        end
    elseif cell.effect == 0x02 then
        --slide down (+period) every non zero tick (first tick or delay)
        if tick > channel.delay.noteDelay then
            local combined = (param1 * 16) + param2
            channel.effect.periodSlide = combined
        end
    elseif cell.effect == 0x03 then
        --slide to note
        local combined = (param1 * 16) + param2
        --this effect has effect memory. if called with 0 argument use last non 0 argument passed
        if combined == 0 then
            combined = channel.effectMemory.slideNoteRate
        else
            channel.effectMemory.slideNoteRate = combined
        end
        channel.effect.slideNoteRate = combined
        channel.state.slideNote = true
    elseif cell.effect == 0x04 then
        --vibrato at speed [param1] and depth [param2]
        --this effect has effect memory. giving parameters of 00 will use last non zero argument to the effect
        if param1 == 0 and param2 == 0 then
            param1 = channel.effectMemory.vibratoSpeed
            param2 = channel.effectMemory.vibratoDepth
        else
            channel.effectMemory.vibratoSpeed = param1
            channel.effectMemory.vibratoDepth = param2
        end
        channel.effect.vibratoSpeed = param1
        channel.effect.vibratoDepth = param2
        if param2 == 0 then
            --if depth is 0 stop vibrato
            channel.state.vibrato = -1
        else
            --else start state machine
            channel.state.vibrato = 0
        end
    elseif cell.effect == 0x05 then
        --volume slide [param1][param2] and slide to note 00
        --slide happens for every non zero tick (tick after noteDelay or 0)
        if tick > 0 then
            if param1 == 0 then
                --slide down
                channel.effect.volumeSlide = -param2
            elseif param2 == 0 then
                --slide up
                channel.effect.volumeSlide = param1
            else
                channel.effect.volumeSlide = 0
            end
        end
        local slideRate = channel.effectMemory.slideNoteRate
        channel.effect.slideNoteRate = slideRate
        channel.state.slideNote = true
    elseif cell.effect == 0x06 then
        --volume slide [param1][param2] and vibrato 00
        --slide happens for every non zero tick (tick after noteDelay or 0)
        if tick > 0 then
            if param1 == 0 then
                --slide down
                channel.effect.volumeSlide = -param2
            elseif param2 == 0 then
                --slide up
                channel.effect.volumeSlide = param1
            else
                channel.effect.volumeSlide = 0
            end
        end
        local vibratoDepth = channel.effectMemory.vibratoDepth
        local vibratoSpeed = channel.effectMemory.vibratoSpeed
        channel.effect.vibratoSpeed = vibratoSpeed
        channel.effect.vibratoDepth = vibratoDepth
        if vibratoDepth == 0 then
            --if depth is 0 stop vibrato...should only accour if effect gets used wrong
            channel.state.vibrato = -1
        else
            --else start the vibrato state machine
            --unless already started
            if channel.state.vibrato == -1 then
                channel.state.vibrato = 0
            end
        end
    elseif cell.effect == 0x07 then
        --tremolo at speed [param1] and depth [param2]
        --this effect has effectMemory
        if param1 == 0 and param2 == 0 then
            param1 = channel.effectMemory.tremoloSpeed
            param2 = channel.effectMemory.tremoloDepth
        else
            channel.effectMemory.tremoloSpeed = param1
            channel.effectMemory.tremoloDepth = param2
        end
        channel.effect.tremoloSpeed = param1
        channel.effect.tremoloDepth = param2
        if param2 > 0 then
            --if depth is non zero start tremolo
            --unless tremolo is already started
            if channel.state.tremolo == -1 then
                channel.state.tremolo = 0
            end
        else
            --stop tremolo is depth is 0
            channel.state.tremolo = -1
        end
    elseif cell.effect == 0x08 then
        --fastTracker panning extension
        --data is processed but stereo is not implimented (yet)
        local combined = (param1 * 16) + param2
        channel.audio.panning = combined
    elseif cell.effect == 0x09 then
        --set sample offset
        local offset = ((param1 * 16) + param2) * 256
        channel.audio.startingOffset = offset
    elseif cell.effect == 0x0A then
        --volume slide
        --happens on every non zero tick
        if tick > 0 then
            if param1 == 0 then
                --slide down
                channel.effect.volumeSlide = -param2
            elseif param2 == 0 then
                --slide up
                channel.effect.volumeSlide = param1
            else
                channel.effect.volumeSlide = 0
            end
        end
    elseif cell.effect == 0x0B then
        --jump to pattern
        local target = (param1 * 16) + param2
        jumpTarget = target
    elseif cell.effect == 0x0C then
        --set volume
        local volume = (param1 * 16) + param2
        --clamp to 0 to 64
        volume = math.max(0, math.min(volume, 64))
        channel.audio.volume = volume
    elseif cell.effect == 0x0D then
        --jump to to row. value of param1 and param2 is DECIMAL coded
        --clamp components for good measure
        local target = (math.min(param1, 9) * 10) + math.min(param2, 9)
        --clamp whole value to 0 to 63
        target = math.max(0, math.min(target, 63))
        rowTarget = target
    elseif cell.effect == 0x0E then
        --extended effects
        if param1 == 0x00 then
            --turn amiga filter on or off
            --not implimented as of now
        elseif param1 == 0x01 then
            --fine slide up
            --happens on zero tick
            if tick == channel.delay.noteDelay then
                --decrement period by param2
                channel.audio.period = channel.audio.period - param2
            end
        elseif param1 == 0x02 then
            --fine slide down
            --happens on zero tick
            if tick == channel.delay.noteDelay then
                --increment period by param2
                channel.audio.period = channel.audio.period + param2
            end
        elseif param1 == 0x03 then
            --apparently glissando control, changing slide to note from a period rate to a note value
            --not implimented as of now but the state is reflected
            if param2 == 0 then
                --turn off glissando if param2 is 0
                channel.state.glissando = false
            else
                --turn on glissando for any other value
                --maybe correct
                channel.state.glissando = true
            end
        elseif param1 == 0x04 then
            --set vibrato waveform
            channel.effect.vibratoWaveform = bit.band(param2, 0x03)
            if bit.band(param2, 0x04) ~= 0 then
                --if bit 2 is set dont loop waveform
                channel.effect.vibratoWaveformRestart = false
            else
                --else do loop waveform
                channel.effect.vibratoWaveformRestart = true
            end
        elseif param1 == 0x05 then
            --set finetune of sample
            channel.audio.finetune = param2
        elseif param1 == 0x06 then
            --loopback effect
            --only on zero tick
            if tick == channel.delay.noteDelay then
                if param2 == 0 then
                    --if 0 then set the loopback to the current row
                    channel.effect.loopbackPoint = currentRow
                else
                    if channel.effect.loopbackCounter >= 0 then
                        --if loopback is active then decrement the counter
                        channel.effect.loopbackCounter = channel.effect.loopbackCounter - 1
                        if channel.effect.loopbackCounter > 0 then
                            --if loopback counter is not finished loop back to the loop point
                            rowTarget = channel.effect.loopbackPoint - 1
                        end
                    else
                        --if no loopback is active set counter to parameter
                        channel.effect.loopbackCounter = param2
                    end
                end
            end
        elseif param1 == 0x07 then
            --set tremolo waveform, same as E4x
            channel.effect.tremoloWaveform = bit.band(param2, 0x03)
            if bit.band(param2, 0x04) ~= 0 then
                --if bit 2 is set dont loop waveform
                channel.effect.vibratoWaveformRestart = false
            else
                --else do loop waveform
                channel.effect.vibratoWaveformRestart = true
            end
        elseif paran1 == 0x08 then
            --stereo extension
            --same as 8xx not implimented yet but data is parsed
            channel.audio.paning = param2 * 16
        elseif param1 == 0x09 then
            --retrigger note
            --only set on zero tick
            if tick == channel.delay.noteDelay then
                channel.effect.retrigger = param2
                --start the retrigger state machine
                channel.state.retriggerCounter = 0
            end
        elseif param1 == 0x0A then
            --fine volume slide up
            --only on first tick
            if tick == channel.delay.noteDelay then
                channel.audio.volume = channel.audio.volume + param2
                --bound from 0 to 64
                channel.audio.volume = math.max(0, math.min(channel.audio.volume, 64))
            end
        elseif param1 == 0x0B then
            --fine volume slide down
            --only on first tick
            if tick == channel.delay.noteDelay then
                channel.audio.volume = channel.audio.volume - param2
                --bound from 0 to 64
                channel.audio.volume = math.max(0, math.min(channel.audio.volume, 64))
            end
        elseif param1 == 0x0C then
            --note cut, turn of note in param2 ticks
            channel.state.noteCut = param2
        elseif param1 == 0x0D then
            --delay note execution
            --set the delay to param2
            channel.delay.noteDelay = param2
        elseif param1 == 0x0E then
            --row delay
            --would repeat the current row param2 times
            if tick == 0 then
                if channel.delay.rowDelay == -1 then
                    --start row delay
                    channel.delay.rowDelay = param2
                    rowTarget = currentRow - 1
                elseif channel.delay.rowDelay > 0 then
                    --continue row delay
                    channel.delay.rowDelay = channel.delay.rowDelay - 1
                    rowTarget = currentRow - 1
                else
                    --end row delay
                    channel.delay.rowDelay = -1
                end
            else
                if channel.delay.rowDelay > 0 then
                    rowTarget = currentRow - 1
                end
            end
        elseif param1 == 0x0F then
            --funkrepeat...not implimented (yet)
            --inverts bytes of looped sample data for "epicness purposes"
            --would need access to the module structure to change sample data
            debugPrint("funkrepeat unimplimented")
        else
            --unknown extended effect
            debugPrint("unknown extended effect "..param1)
        end
    elseif cell.effect == 0x0F then
        --set TPR or BPM
        if tick == channel.delay.noteDelay then
            local rate = (param1 * 16) + param2
            if rate > 0 then
                if rate < 32 then
                    --this is a TPR value (rasters per tick)
                    --print("TPR rate")
                    rate = rate
                else
                    --this is a tempo value
                    --print("BPM rate")
                    --set raster rate of config
                    --hacky way but this is a quick and dirty fix
                    config.rasterRate = (rate * 24) / 60
                    rate = -1
                end
                newRate = rate
            end
        end
    else
        --unknown effect
        debugPrint("unknown effect "..cell.effect)
    end
    --calculate effects
    if channel.state.arpegio >= 0 then
        --if arpegio is enabled set the right arpegio value
        if tick == 0 then
            --gets retriggered every row
            channel.state.arpegio = 0
        end
        if channel.state.arpegio == 0 then
            channel.audio.arpegio = 0
            channel.state.arpegio = 1
        elseif channel.state.arpegio == 1 then
            channel.audio.arpegio = channel.effect.arpegioA
            channel.state.arpegio = 2
        else
            channel.audio.arpegio = channel.effect.arpegioB
            channel.state.arpegio = 0
        end
    else
        --if not reset arpegio value to 0 (no change)
        channel.audio.arpegio = 0
    end
    if channel.state.noteCut > tick then
        --stop retriggering when cut
        channel.state.retriggerCounter = -1
    end

    channel.audio.period = math.max(config.periodMin, math.min(config.periodMax, channel.audio.period + channel.effect.periodSlide))
    if channel.state.vibrato >= 0 then
        --if vibrato is active calculate it
        local vibVal = getModulationValue(channel.effect.vibratoWaveform, channel.state.vibrato)
        vibVal = vibVal * channel.effect.vibratoDepth
        channel.audio.vibrato = vibVal
        channel.state.vibrato = channel.state.vibrato + channel.effect.vibratoSpeed
        if channel.state.vibrato > 63 then
            --when overflowing the vibrato counter restart or stop based on restart flag
            if channel.effect.vibratoWaveformRestart == true then
                channel.state.vibrato = channel.state.vibrato - 64
            else
                channel.state.vibrato = -1
            end
        end
    else
        --if not set value to 0 (no effect)
        channel.audio.vibrato = 0
    end
    if channel.state.tremolo >= 0 then
        --if tremolo is active calculate it
        local tremVal = getModulationValue(channel.effect.tremoloWaveform, channel.state.tremolo)
        tremVal = ((tremVal + 1) / 2) * channel.effect.tremoloDepth
        channel.audio.tremolo = tremVal
        channel.state.tremolo = channel.state.tremolo + channel.effect.tremoloSpeed
        if channel.state.tremolo > 63 then
            --when overflowing the tremolo counter restart or stop based on restart flag
            if channel.effect.tremoloWaveformRestart == true then
                channel.state.tremolo = channel.state.tremolo - 64
            else
                channel.state.tremolo = -1
            end
        end
    else
        --if not set value to 0 (no effect)
        channel.audio.tremolo = 0
    end
    channel.audio.volume = math.max(0, math.min(channel.effect.volumeSlide + channel.audio.volume, 64))
    if channel.state.retriggerCounter >= 0 then
        --if retrigger is active calculate it and restart sample if needed
        if channel.state.retriggerCounter > channel.effect.retrigger + 1 then
            --restart sample
            channel.audio.pos = channel.audio.startingOffset
            --and reset retriggerCounter
            channel.state.retriggerCounter = 0
        else
            channel.state.retriggerCounter = channel.state.retriggerCounter + 1
        end
    end

    --update sample and period based on cell
    if cell.sample > 0 and tick == channel.delay.noteDelay then
        channel.audio.sample = cell.sample
        --channel.audio.pos = channel.audio.startingOffset
    end
    if cell.period > 0 and tick == channel.delay.noteDelay then
        if channel.state.slideNote == true then
            channel.effect.slideNoteTarget = cell.period
        else
            channel.audio.period = cell.period
        end
        if module.info.sample[channel.audio.sample].loopLength <= 1 or cell.sample > 0 then
            --for non looping effect reset position
            --or if we latched a new sample
            channel.audio.pos = channel.audio.startingOffset
        end

    end
    if channel.state.retriggerCounter >= channel.effect.retrigger then
        --retrigger channel
        channel.audio.pos = channel.audio.startingOffset
        if module.info.sample[channel.audio.sample] ~= nil then
            --channel.audio.volume = module.info.sample[channel.audio.sample].volume
            --channel.audio.finetune = module.info.sample[channel.audio.sample].finetune
        end
        channel.state.retriggerCounter = 0
    end
    if channel.state.retriggerCounter >= 0 and tick == 0 then
        channel.state.retriggerCounter = channel.state.retriggerCounter + 1
    end

    --handle slide note
    if channel.state.slideNote == true then
        local delta = channel.effect.slideNoteTarget - channel.audio.period
        if delta > 0 then
            --sliding down to note
            delta = math.min(delta, channel.effect.slideNoteRate)
            channel.audio.period = channel.audio.period + delta
        elseif delta < 0 then
            --sliding up to note
            delta = math.max(delta, -channel.effect.slideNoteRate)
            channel.audio.period = channel.audio.period + delta
        end
        if channel.effect.slideNoteTarget == channel.audio.period then
            --reached note, no more sliding
            channel.state.slideNote = false
        end
    end

    --calculate rate
    local finetune = channel.audio.finetune
    if finetune > 7 then
        finetune = finetune - 16
    end
    local finetuneFactor = semi2periodFactor(finetune / 8)
    local vibratoFactor = semi2periodFactor(channel.audio.vibrato)
    local arpegioFactor = semi2periodFactor(channel.audio.arpegio)
    local finalPeriod = (channel.audio.period + channel.audio.vibrato) * finetuneFactor * arpegioFactor
    --local finalPeriod = channel.audio.period --ignore fine tune and stuff for now
    --convert to delta rate
    local deltaRate = (config.clock / finalPeriod) / config.sampleRate
    channel.audio.delta = deltaRate

    return jumpTarget, rowTarget, newRate
end
local function channelCalculate(channel, module, sampleCount, tick)
    local samples = {}
    samples[sampleCount] = 0 --presize the array to reduce overhead
    local preView = {}
    local preViewAverage = 0
    local previewCount = 16
    local previewInterval = math.max(1, math.floor(sampleCount / previewCount))

    local v = math.max(0, math.min(channel.audio.volume + channel.audio.tremolo, 64)) / 64
    local samp = channel.audio.sample
    local pos = channel.audio.pos
    local delta = channel.audio.delta
    local cut = channel.state.noteCut

    for i = 1, sampleCount do
        local s = 0
        if cut < tick then
            s = readSample(module, samp, pos) * v
        end
        samples[i] = s
        if i % previewInterval == 0 then
            table.insert(preView, s)
            preViewAverage = preViewAverage + math.abs(s)
        end
        pos = advanceSamplepoint(module, samp, pos , delta)
    end

    channel.audio.pos = pos

    while #preView < previewCount do
        table.insert(preView, 0)
    end
    preViewAverage = preViewAverage / previewCount
    local preViewData = {
        sample = preView,
        average = preViewAverage
    }
    return samples, preViewData
end
local function playMod(module, speaker)
    if module == nil then
        return false, "no module given"
    end
    if speaker == nil then
        speaker = peripheral.find("speaker")
        if speaker == nil then
            return false, "no speaker found"
        end
    end

    local players = {}
    for i = 1, module.info.channels do
        players[i] = copy(channelTemplate)
    end

    local tpr = 6
    local patternIndex = 1
    local row = 1
    local pattern = module.info.orderList.list[1] + 1 --start on first order list pattern

    local pause = config.startPaused
    local stop = false
    local volume = 1.0
    local singleStep = false

    local tick = 0
    local tickLeft = tpr
    local ready = true --assume that the speaker is imediatly ready to play data

    while stop == false do
        local mixedSamples = {}

        local oldPattern = pattern
        local oldRow = row
        local oldPatternIndex = patternIndex

        while #mixedSamples < config.minimumBufferSize and stop == false do
            local nextPattern = -1
            local nextRow = -1
            local nextTpr = -1
            local breakHappened = false

            --show data
            --term.write(string.format("%02d:", row))
            for i = 1, #players do
                --term.write(string.format(" %s", module.pattern.pattern[pattern][i][row].rawHex))
            end
            --print("")

            local sampleBuffers = {}
            local preViews = {}
            local length = 0
            if tickLeft < 0 then
                --leftover tick from last row
                local leftover = math.min(1, 1 + tickLeft)
                local stepDist = math.floor((config.sampleRate / config.rasterRate) * leftover) --length of leftover sample
                length = length + stepDist
                for chn, player in ipairs(players) do
                    local buffer = channelCalculate(player, module, stepDist, tick)
                    if sampleBuffers[chn] == nil then
                        sampleBuffers[chn] = {}
                    end
                    for i = 1, stepDist do
                        table.insert(sampleBuffers[chn], buffer[i])
                    end
                end
                tickLeft = tickLeft + tpr
            else
                tickLeft = tpr
            end
            tick = 0
            while tickLeft > 0 do
                local stepLength = math.min(1, tickLeft)
                local stepDist = math.floor((config.sampleRate / config.rasterRate) * stepLength) --length of sample to calculate
                length = length + stepDist
                for chn, player in ipairs(players) do
                    local cell = module.pattern.pattern[pattern][chn][row]
                    local TjumpTarget, TrowTarget, Ttpr = channelTick(player, module, cell, row, tick)
                    if TjumpTarget >= 0 then
                        nextPattern = TjumpTarget
                    end
                    if TrowTarget >= 0 then
                        nextRow = TrowTarget
                        if cell.effect == 0x0D then
                            breakHappened = true
                        end
                    end
                    if Ttpr >= 0 and tick == 0 then
                        tpr = Ttpr --update imediatly for propper playback
                        tickLeft = tpr
                    end
                    if sampleBuffers[chn] == nil then
                        sampleBuffers[chn] = {}
                    end
                    local buffer = {}
                    if tick == 0 then
                        buffer, preViews[chn] = channelCalculate(player, module, stepDist, tick)
                    else
                        buffer, _ = channelCalculate(player, module, stepDist, tick)
                    end
                    for i = 1, stepDist do
                        table.insert(sampleBuffers[chn], buffer[i])
                    end
                end

                tickLeft = tickLeft - 1
                tick = tick + 1
            end
            for s = 1, length do
                local mixed = 0
                for chn = 1, #players do
                    mixed = mixed + sampleBuffers[chn][s]
                end
                mixed = mixed / #players
                table.insert(mixedSamples, mixed)
            end

            local eventData = {
                row = row,
                pattern = pattern,
                patternIndex = patternIndex,
                preview = preViews
            }
            os.queueEvent("mod_tick", eventData)

            oldPattern = pattern
            oldRow = row
            oldPatternIndex = patternIndex
            --check for jumps
            if nextRow >= 0 or nextPattern >= 0 then
                if nextPattern >= 0 then
                    --jump to pattern happened
                    pattern = nextPattern + 1
                    pattern = math.max(1, math.min(pattern, module.info.patternCount))
                    row = 1
                end
                if nextRow >= 0 then
                    --jump to row
                    row = math.max(1, math.min(nextRow + 1, 64))
                    --figure out if it was a pattern break or a loop
                    if breakHappened == true then
                        --when a pattern break happens the orderlist counter advances and the next pattern gets loaded
                        if nextPattern < 0 then
                            --unless patternIndex got already advanced by nextPattern
                            patternIndex = patternIndex + 1
                        end
                        --check if we hit the end
                        if patternIndex > module.info.orderList.length then
                            if module.info.orderList.restartPoint <= module.info.orderList.length and config.loop == true then
                                --if valid restart point and looping enabled go there
                                patternIndex = module.info.orderList.restartPoint + 1
                                pattern = module.info.orderList.list[patternIndex] + 1
                                row = 1
                            else
                                stop = true
                            end
                        else
                            --if not load next pattern
                            pattern = module.info.orderList.list[patternIndex] + 1
                            pattern = math.max(1, math.min(pattern, module.info.patternCount + 1))
                        end
                    end
                end
            else
                --normal advancing
                row = row + 1
                if row > 64 then
                    --advance to next pattern
                    row = 1
                    patternIndex = patternIndex + 1
                    --check if we hit the end
                    if patternIndex > module.info.orderList.length then
                        if module.info.orderList.restartPoint <= module.info.orderList.length and config.loop == true then
                            --if valid restart point restart
                            patternIndex = module.info.orderList.restartPoint + 1
                            pattern = module.info.orderList.list[patternIndex] + 1
                            row = 1
                        else
                            stop = true
                        end
                    else
                        --if not load next pattern
                        pattern = module.info.orderList.list[patternIndex] + 1
                        pattern = math.max(1, math.min(pattern, module.info.patternCount + 1))
                    end
                end
            end
        end

        --wait for empty speaker buffer and process events
        local timeout = os.startTimer(2) --2 second timeout for first sample because the speaker event will not happen
        while true do
            if pause == false and ready == true then
                break
            end
            local event, parameter = os.pullEvent()
            if event == "speaker_audio_empty" then
                ready = true
                os.cancelTimer(timeout)
            end
            if event == "timer" and parameter == timeout then
                ready = true
            end
            if event == "mod_pause" then
                pause = true
            end
            if event == "mod_play" then
                pause = false
            end
            if event == "mod_stop" then
                stop = true
                return true, "stopped by event"
            end
            if event == "key_disabled" then
                if parameter == keys.space then
                    pause = not pause
                    if pause == true then
                        print("paused")
                    else
                        print("play")
                    end
                elseif parameter == keys.q then
                    print("exit")
                    return true, "stopped by user"
                elseif parameter == keys.s then
                    print("single step")
                    pause = true
                    singleStep = true
                elseif parameter == keys.d then
                    print("dump")
                    local dumpPath = "/modPlayer/dump.txt"
                    local dumpFile = fs.open(dumpPath, "w")
                    dumpFile.write(string.format("------\ndump of %s\n@pattern %d; row %d; patternIndex %d of %d\n", module.info.titel, oldPattern, oldRow, oldPatternIndex, module.info.orderList.length))
                    dumpFile.write(string.format("tpr rate %d\n", tpr))
                    dumpFile.write("------\nPlayer state\n")
                    dumpFile.write(textutils.serialise(players))
                    dumpFile.write("\n------\nCurrent cell\n")
                    for i = 1, #players do
                        dumpFile.write(textutils.serialise(module.pattern.pattern[oldPattern][i][oldRow]))
                        dumpFile.write("\n")
                    end
                    dumpFile.close()
                end
            end
            if event == "mod_volume" then
                volume = math.max(0, math.min(parameter, 1))
            end
            if singleStep == true and ready == true then
                singleStep = false
                break
            end
        end

        local success = speaker.playAudio(mixedSamples, volume)
        if success == false then
            debugPrint("playAudio failed")
        end
        ready = false

        if stop == true then
            break
        end
    end

    return true, "finished"
end
local function getConfig()
    return config
end

local lib = {
    loadMod = loadMod,
    playMod = playMod,
    getConfig = getConfig
}

--i dont know why but if i dont wrap the return in this pointless if lua complains about the leftover code after this
--maybe because of unreachable code??
if true == true then
    return lib
end


--test case to play samples interactively
local sampleSize = 4000
local sample = 1
local samplePoint = 0
local rate = 0.2

print("interactive sample test")
print("[space] to retrigger sample")
print("[left] [right] to change sample")
print("[up] [down] to change pitch")

print("sample "..sample..":"..module.info.sample[sample].name)
print("rate "..rate)

while true do
    local sampleBuffer = {}
    for i = 1, sampleSize do
        sampleBuffer[i] = readSample(module, sample, samplePoint)
        samplePoint = advanceSamplepoint(module, sample, samplePoint, rate)
    end

    local timeout = os.startTimer(1)
    local ready = false
    while true do
        local event, parameter = os.pullEvent()
        if event == "timer" and parameter == timeout then
            ready = true
        elseif event == "speaker_audio_empty" then
            ready = true
            os.cancelTimer(timeout)
        elseif event == "key" then
            if parameter == keys.space then
                --retrigger sample
                print("retrigger")
                samplePoint = 0
            elseif parameter == keys.right then
                --next sample
                sample = sample + 1
                if sample > module.info.samples then
                    sample = module.info.samples
                end
                samplePoint = 0
                print("sample "..sample..":"..module.info.sample[sample].name)
            elseif parameter == keys.left then
                --prev sample
                sample = sample - 1
                if sample < 1 then
                    sample = 1
                end
                samplePoint = 0
                print("sample "..sample..":"..module.info.sample[sample].name)
            elseif parameter == keys.up then
                --increase rate
                rate = rate + 0.05
                print("rate "..rate)
            elseif parameter == keys.down then
                --decrease rate
                rate = rate - 0.05
                if rate < 0.05 then
                    rate = 0.05
                end
                print("rate "..rate)
            end
        end
        if ready == true then
            break
        end
    end
    speaker.playAudio(sampleBuffer, 1.0)
end
