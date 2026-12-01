-- The Last Caretaker Co-op - unofficial multiplayer mod, MIT license
-- Rotations. Field names come from the engine's name table, which ignores upper and lower case: on some versions
-- "Pitch" arrives as "pitch". Reading tries every spelling, writing provides them all.
local R = {}
local function field(name)
  local low, up = name:lower(), name:upper()
  return function(t)
    local v = t[name]
    if type(v) ~= "number" then v = t[low] end
    if type(v) ~= "number" then v = t[up] end
    if type(v) ~= "number" then error("rotation without " .. name, 2) end
    return v
  end
end
R.p, R.w, R.r = field("Pitch"), field("Yaw"), field("Roll")
function R.make(p, w, r)
  return { Pitch = p, Yaw = w, Roll = r, pitch = p, yaw = w, roll = r, PITCH = p, YAW = w, ROLL = r }
end
return R
