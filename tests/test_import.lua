local source = ...
local results = {}
local function run(name, failure)
    local originalIO, originalOS = io, os
    local root, id, transfer = 'C:/fixture/saves/', '11111111111111111', string.rep('a',32)
    local slot = id .. '/' .. id .. '_1'
    local incoming = id .. '/coop_incoming_' .. transfer
    local temporary = id .. '/coop_native_' .. transfer
    local targetFile = root .. slot .. '.sav'
    local backup = 'C:/fixture/backup.sav'
    local data = {['coop_import.txt']='version=1\nsource='..incoming..'\nslot='..slot..'\nroot='..root..'\ntransfer='..transfer..'\nbackup='..backup..'\n',
                  [root..incoming..'.sav']='received raw Oodle bytes', [targetFile]='old guest save', [backup]='old guest save'}
    if failure == 'changed' then data[targetFile]='newer guest save' end
    io = {open=function(path,mode)
        if not data[path] then return nil end
        return {read=function() return data[path] end,close=function() end}
    end}
    os = {remove=function(path) if not data[path] then return nil end data[path]=nil return true end,
          rename=function(a,b)
              if failure == 'publish' and a == root..temporary..'.sav' then return nil,'fixture refusal' end
              if not data[a] or data[b] then return nil,'not available' end
              data[b]=data[a];data[a]=nil;return true
          end}
    local function object(value)
        return {IsValid=function() return true end,SetSlotName=function(self,s) self.slot=s end,
                GetSlotName=function(self) return self.slot end,slot=value}
    end
    local gs={DoesSaveGameExist=function(_,s) return data[root..s..'.sav']~=nil end,
        LoadGameFromSlot=function(_,s)
            if failure == 'decode' and s==incoming then return nil end
            local raw=data[root..s..'.sav']
            if raw=='received raw Oodle bytes' then return object('host/host_4') end
            if raw=='native:'..slot then return object(slot) end
            return nil
        end,
        SaveGameToSlot=function(_,sg,s)
            if failure=='save' then return false end
            data[root..s..'.sav']='native:'..sg.slot;return true
        end}
    local module = assert(loadfile(source))()
    local ok, err=module.complete(slot,gs)
    io,os=originalIO,originalOS
    if failure then
        assert(not ok,name..' should fail')
        assert(data[targetFile] == (failure=='changed' and 'newer guest save' or 'old guest save'),name..' changed original')
    else
        assert(ok,err)
        assert(data[targetFile]=='native:'..slot,'wrong guest save')
        assert(data[backup]=='old guest save','lost backup')
        assert(not data['coop_import.txt'],'pending not cleared')
        assert(not data[root..incoming..'.sav'],'staged input not cleared')
    end
    results[#results+1]=name
end
run('native import and publish',nil)
run('decode failure preserves old save','decode')
run('native save failure preserves old save','save')
run('changed target is protected','changed')
run('publish failure rolls back','publish')
return table.concat(results,'; ')
