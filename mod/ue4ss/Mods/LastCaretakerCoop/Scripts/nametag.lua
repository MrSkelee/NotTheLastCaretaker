-- The Last Caretaker Co-op - unofficial multiplayer mod, MIT license
-- Name above the other player. UE4SS cannot build the FText needed by a text component on this game version,
-- so the letters are drawn with small flat blocks (5x7 font, one block per horizontal run).
local Rot = require("rot")
local N = {}
local FONT = {
  A = "0E11111F111111", B = "1E11111E11111E", C = "0E11101010110E", D = "1E11111111111E", E = "1F10101E10101F", F = "1F10101E101010",
  G = "0E11101713110F", H = "1111111F111111", I = "0E04040404040E", J = "0702020202120C", K = "11121418141211", L = "1010101010101F",
  M = "111B1515111111", N = "11191513111111", O = "0E11111111110E", P = "1E11111E101010", Q = "0E11111115120D", R = "1E11111E141211",
  S = "0F10100E01011E", T = "1F040404040404", U = "1111111111110E", V = "11111111110A04", W = "1111111515150A", X = "11110A040A1111",
  Y = "11110A04040404", Z = "1F01020408101F", ["0"] = "0E11131519110E", ["1"] = "040C040404040E", ["2"] = "0E11010204081F", ["3"] = "1F02040201110E",
  ["4"] = "02060A121F0202", ["5"] = "1F101E0101110E", ["6"] = "0608101E11110E", ["7"] = "1F010204080808", ["8"] = "0E11110E11110E", ["9"] = "0E11110F01020C",
  ["-"] = "0000001F000000", ["_"] = "0000000000001F", ["."] = "00000000000C0C", ["?"] = "0E110102040004", [" "] = "00000000000000"
}
local FOLD = {}
for base, list in pairs({ A = "àáâäãÀÁÂÄÃ", E = "èéêëÈÉÊË", I = "ìíîïÌÍÎÏ", O = "òóôöõÒÓÔÖÕ", U = "ùúûüÙÚÛÜ", N = "ñÑ", C = "çÇ" }) do
  for ch in list:gmatch("[\194-\244][\128-\191]*") do FOLD[ch] = base end
end
-- list of blocks { column, row, width } and total width in pixels
function N.layout(name)
  local out, x, n = {}, 0, 0
  for ch in name:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    n = n + 1
    if n > 20 then break end
    local g = FONT[FOLD[ch] or ch:upper()] or FONT["?"]
    for row = 0, 6 do
      local bits, start = tonumber(g:sub(row * 2 + 1, row * 2 + 2), 16), nil
      for col = 0, 5 do
        local on = col < 5 and bits & (16 >> col) ~= 0
        if on and not start then start = col
        elseif not on and start then
          out[#out + 1] = { x + start, row, col - start }
          start = nil
        end
      end
    end
    x = x + 6
  end
  return out, math.max(0, x - 1)
end

local PX, HEIGHT = 1.1, 112
N.material = "/Engine/EngineMaterials/EmissiveMeshMaterial.EmissiveMeshMaterial"
local tag, tagFor, tagName, retry, check = nil, nil, nil, 0, 0
local function ok(o) return type(o) == "userdata" and o:IsValid() end
local function asset(p)
  local o = StaticFindObject(p)
  if not ok(o) then
    LoadAsset(p)
    o = StaticFindObject(p)
  end
  if ok(o) then return o end
end
function N.build(world, at, name)
  local mesh, mat = asset("/Engine/BasicShapes/Cube.Cube"), asset(N.material)
  local comp = StaticFindObject("/Script/Engine.StaticMeshComponent")
  if not mesh or not ok(comp) then return end
  local a = world:SpawnActor(StaticFindObject("/Script/Engine.StaticMeshActor"), at, Rot.make(0, 0, 0))
  if not ok(a) then return end
  a.StaticMeshComponent:SetMobility(2)
  a:SetActorEnableCollision(false)
  local blocks, width = N.layout(name)
  for _, b in ipairs(blocks) do
    local w = b[3] * PX
    -- seen from the front (+X of the actor) the right hand side is -Y
    local c = a:AddComponentByClass(comp, false, { Rotation = { X = 0.0, Y = 0.0, Z = 0.0, W = 1.0 },
      Translation = { X = 0.0, Y = (width / 2 - b[1]) * PX - w / 2, Z = (3 - b[2]) * PX }, Scale3D = { X = 0.004, Y = w / 100, Z = PX / 100 } }, false)
    if ok(c) then
      c:SetCollisionEnabled(0)
      c:SetCastShadow(false)
      c:SetStaticMesh(mesh)
      if mat then c:SetMaterial(0, mat) end
    end
  end
  return a
end
function N.drop()
  if ok(tag) and not tag:IsActorBeingDestroyed() then tag:K2_DestroyActor() end
  tag, tagFor, tagName = nil, nil, nil
end
function N.forget() tag, tagFor, tagName, retry = nil, nil, nil, 0 end
-- every frame: above the avatar, turned towards the local camera
function N.update(avatar, world, name, controller, now)
  if not ok(avatar) or not name or name == "" then
    if tag then N.drop() end
    return
  end
  local l = avatar:K2_GetActorLocation()
  local x, y, z = l.X, l.Y, l.Z + HEIGHT
  if not ok(tag) or tagName ~= name or tagFor ~= avatar:GetAddress() then
    if now < retry then return end
    retry = now + 3
    N.drop()
    tag = N.build(world, { X = x, Y = y, Z = z }, name)
    tagFor, tagName = avatar:GetAddress(), name
    print("[Coop] name tag: " .. name .. " " .. (ok(tag) and "shown" or "NOT created") .. "\n")
    return
  end
  local cam = controller.PlayerCameraManager
  if not ok(cam) then return end
  local c = cam:GetCameraLocation()
  tag:K2_TeleportTo({ X = x, Y = y, Z = z }, Rot.make(0, math.deg(math.atan(c.Y - y, c.X - x)), 0))
  if now >= check then
    check = now + 1
    -- refused teleport or hidden actor: start again near the avatar
    local p = tag:K2_GetActorLocation()
    if math.abs(p.X - x) + math.abs(p.Y - y) + math.abs(p.Z - z) > 400 then
      print("[Coop] name tag left behind, rebuilding\n")
      N.drop()
    elseif tag.bHidden then
      tag:SetActorHiddenInGame(false)
    end
  end
end
return N
