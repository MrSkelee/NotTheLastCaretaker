-- The Last Caretaker Co-op - unofficial multiplayer mod, MIT license
-- Append-only files shared with the TCP bridge: nobody ever truncates them, so no message can be lost.
local M = { connected = false, role = "H" }
local sid, fout, fin, buf, nextCheck = nil, nil, nil, "", 0

local function slurp(p)
  local f = io.open(p, "r")
  if not f then return end
  local s = f:read("*a")
  f:close()
  return s
end

function M.update(now)
  if now < nextCheck then return end
  nextCheck = now + 0.5
  local raw = slurp("coop_session.txt") or ""
  local id, role, st = raw:match("^(%d+) ([HC]) ([01])")
  if not id then return end
  if id ~= sid then
    if fout then fout:close() end
    if fin then fin:close() end
    sid, buf = id, ""
    fout = io.open("coop_out_" .. id .. ".log", "ab")
    fin = io.open("coop_in_" .. id .. ".log", "rb")
  end
  M.role = role
  M.peer = raw:match("^[^\r\n]*\r?\n([^\r\n]+)")
  M.connected = st == "1"
end

function M.discard()
  buf = ""
  if fin then fin:seek("end", 0) end
end

function M.send(l) if fout then fout:write(l, "\n") end end
function M.flush() if fout then fout:flush() end end

function M.receive(cb)
  if not fin then return end
  fin:seek("cur", 0)
  local d = fin:read("*a")
  if not d or d == "" then return end
  buf = buf .. d
  local pos = 1
  while true do
    local e = buf:find("\n", pos, true)
    if not e then break end
    cb((buf:sub(pos, e - 1):gsub("\r$", "")))
    pos = e + 1
  end
  buf = buf:sub(pos)
end

return M
