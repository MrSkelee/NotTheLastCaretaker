-- The Last Caretaker Co-op - unofficial multiplayer mod, MIT license
-- What the other player holds/wears and their lights, shown on the avatar.
-- Real equipment actors expect a player controller, so only their meshes and lights are copied.
local Rot = require("rot")
local G = {}
local function ok(o) return type(o) == "userdata" and o:IsValid() end
local function path(o) return (o:GetFullName():gsub("^%S+%s+", "")) end
local log = function(s) print("[Gear] " .. s .. "\n") end
local lastErr
local function try(f, ...)
  local good, a, b = pcall(f, ...)
  if good then return a, b end
  if lastErr ~= a then
    lastErr = a
    log("error: " .. tostring(a))
  end
end
local function unwrap(e)
  if type(e) == "userdata" and e:type() == "RemoteUnrealParam" then return e:get() end
  return e
end
local function each(list, f)
  if type(list) == "table" then
    for _, e in pairs(list) do f(unwrap(e)) end
  elseif list then
    list:ForEach(function(_, e) f(unwrap(e)) end)
  end
end
local function class(p)
  local c = StaticFindObject(p)
  if ok(c) then return c end
end

-- ---------- rotation math (same convention as Unreal) ----------
local rad, sin, cos, atan = math.rad, math.sin, math.cos, math.atan
function G.axes(p, w, r)
  p, w, r = rad(p), rad(w), rad(r)
  local sp, cp, sy, cy, sr, cr = sin(p), cos(p), sin(w), cos(w), sin(r), cos(r)
  return { cp * cy, cp * sy, sp }, { sr * sp * cy - cr * sy, sr * sp * sy + cr * cy, -sr * cp },
    { -(cr * sp * cy + sr * sy), cy * sr - cr * sp * sy, cr * cp }
end
local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
-- transform of `c` expressed in the frame of `b` ({x,y,z,p,w,r} each)
function G.relative(b, c)
  local bx, by, bz = G.axes(b.p, b.w, b.r)
  local d = { c.x - b.x, c.y - b.y, c.z - b.z }
  local cx, cy, cz = G.axes(c.p, c.w, c.r)
  local function to(v) return { dot(v, bx), dot(v, by), dot(v, bz) } end
  local x, y, z = to(cx), to(cy), to(cz)
  local p = math.deg(atan(x[3], math.sqrt(x[1] ^ 2 + x[2] ^ 2)))
  local w = math.deg(atan(x[2], x[1]))
  local sy = { -sin(rad(w)), cos(rad(w)), 0 }
  local r = math.deg(atan(dot(z, sy), dot(y, sy)))
  local l = to(d)
  return { x = l[1], y = l[2], z = l[3], p = p, w = w, r = r }
end

-- ---------- sender ----------
local function frame(loc, rot) return { x = loc.X, y = loc.Y, z = loc.Z, p = Rot.p(rot), w = Rot.w(rot), r = Rot.r(rot) } end
local function equipped(pawn)
  local out, seen = {}, {}
  local function add(a)
    if ok(a) and not seen[a:GetAddress()] and not a:IsActorBeingDestroyed() then
      seen[a:GetAddress()] = true
      out[#out + 1] = a
    end
  end
  local h, e = pawn.WeaponHolsterComponent, pawn.EquipmentComponent
  for i = 0, 9 do
    if ok(h) then try(function() add(h:GetSlotActor(i)) end) end
    if ok(e) then try(function() add(e:GetEquippedSlotActor(i)) end) end
  end
  return out
end
local function meshes(a, out, sig)
  if a.bHidden then return end
  local root = a:K2_GetRootComponent()
  if not ok(root) then return end
  local parent, socket = root:GetAttachParent(), root:GetAttachSocketName()
  local base
  if ok(parent) then
    base = frame(parent:GetSocketLocation(socket), parent:GetSocketRotation(socket))
  else
    base = frame(root:K2_GetComponentLocation(), root:K2_GetComponentRotation())
  end
  local static, skinned = class("/Script/Engine.StaticMeshComponent"), class("/Script/Engine.SkinnedMeshComponent")
  each(a:K2_GetComponentsByClass(class("/Script/Engine.MeshComponent")), function(c)
    if #out >= 24 or not ok(c) or not c:IsVisible() then return end
    local kind, mesh
    if c:IsA(static) then kind, mesh = "s", c.StaticMesh
    elseif c:IsA(skinned) then kind, mesh = "k", c.SkinnedAsset end
    if not kind or not ok(mesh) then return end
    local rel = G.relative(base, frame(c:K2_GetComponentLocation(), c:K2_GetComponentRotation()))
    local s = c:K2_GetComponentScale()
    local sk = socket:ToString()
    out[#out + 1] = string.format("%s,%s,%s,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.2f,%.2f,%.2f", kind, path(mesh), sk,
      rel.x, rel.y, rel.z, rel.p, rel.w, rel.r, s.X, s.Y, s.Z)
    sig[#sig + 1] = path(mesh) .. sk
  end)
end
local function lights(a, out)
  local spot = class("/Script/Engine.SpotLightComponent")
  local point = class("/Script/Engine.PointLightComponent")
  each(a:K2_GetComponentsByClass(point), function(c)
    if #out >= 4 or not ok(c) or not c:IsVisible() or c.Intensity <= 0 then return end
    local isSpot = c:IsA(spot)
    local col = c.LightColor
    out[#out + 1] = string.format("%s,%.1f,%d,%.0f,%.1f,%.1f,%d,%d,%d", isSpot and "spot" or "point", c.Intensity, c.IntensityUnits,
      c.AttenuationRadius, isSpot and c.InnerConeAngle or 0, isSpot and c.OuterConeAngle or 0, col.R, col.G, col.B)
  end)
end
local lastSig, lastLights, lastLayer, nextScan, offSince = nil, nil, nil, 0, nil
function G.reset() lastSig, lastLights, lastLayer, nextScan = nil, nil, nil, 0 end
function G.forget() lastSig, lastLights, lastLayer = nil, nil, nil end -- the other PC asks for everything again
function G.scan(pawn, now, send)
  if now < nextScan then return end
  nextScan = now + 0.2
  local list = equipped(pawn)
  local m, sig, l = {}, {}, {}
  for _, a in ipairs(list) do
    try(meshes, a, m, sig)
    try(lights, a, l)
  end
  try(lights, pawn, l)
  -- tools animate the body through a linked layer (ABP_Equipment_*): without it attacks are not visible
  local layer = "-"
  local h = pawn.WeaponHolsterComponent
  for i = 0, 9 do
    if layer ~= "-" or not ok(h) then break end
    try(function()
      local a = h:GetSlotActor(i)
      if ok(a) and not a.bHidden and not a:IsActorBeingDestroyed() then
        local l = a.EquipmentAnimationBlueprint
        if ok(l) then layer = path(l) end
      end
    end)
  end
  if layer ~= lastLayer then
    lastLayer = layer
    send("B\t" .. layer)
  end
  local s = table.concat(sig, "|")
  if s ~= lastSig then
    if lastSig == nil or s ~= "" then log(string.format("equipment: %d actors, %d meshes", #list, #m)) end
    lastSig = s
    send("A\t" .. (#m > 0 and table.concat(m, "|") or "-"))
  end
  local ls = #l > 0 and table.concat(l, "|") or "-"
  -- a lamp with a low battery flickers: only a real switch-off is sent
  if ls == "-" and lastLights and lastLights ~= "-" then
    offSince = offSince or now
    if now - offSince < 0.7 then return end
  else
    offSince = nil
  end
  if ls ~= lastLights then
    lastLights = ls
    send("J\t" .. ls)
  end
end

-- ---------- animations (melee, shots, reload...) ----------
local assetOf -- set below
local bodies, bodiesOf, nextBodies, playing = {}, nil, 0, {}
local function skeletons(a)
  local out, cls = {}, class("/Script/Engine.SkeletalMeshComponent")
  each(a:K2_GetComponentsByClass(cls), function(c)
    if ok(c) then out[#out + 1] = { c = c, name = c:GetFName():ToString() } end
  end)
  return out
end
function G.montages(pawn, now, send)
  if bodiesOf ~= pawn:GetAddress() or now >= nextBodies then
    bodiesOf, nextBodies = pawn:GetAddress(), now + 5
    bodies = skeletons(pawn)
  end
  for _, b in ipairs(bodies) do
    local anim = ok(b.c) and b.c:GetAnimInstance()
    local m = ok(anim) and anim:GetCurrentActiveMontage() or nil
    local last = playing[b.name]
    if ok(m) then
      local p, pos = path(m), anim:Montage_GetPosition(m)
      if not last or last.p ~= p or pos < last.pos - 0.05 then
        send("I\t" .. b.name .. "," .. p)
      end
      playing[b.name] = { p = p, pos = pos }
    elseif last then
      playing[b.name] = nil
    end
  end
end
local playLog = 0
local BASE_LAYER = "/Game/Characters/Mannequins/Animations/ABP_Equipment_Base.ABP_Equipment_Base_C"
local wantLayer, linked, linkedOf, tempUntil = "-", nil, nil, 0
local function setLayer(avatar, p)
  local body = avatar.Mesh
  if not ok(body) then return end
  if linkedOf ~= avatar:GetAddress() then linked, linkedOf = nil, avatar:GetAddress() end
  if linked == p then return end
  if linked then
    local old = assetOf(linked)
    if old then body:UnlinkAnimClassLayers(old) end
  end
  linked = p
  if not p then return end
  local c = assetOf(p)
  if c and c:IsA(class("/Script/CoreUObject.Class")) then
    body:LinkAnimClassLayers(c)
    log("avatar animation layer: " .. p:match("[^%.]+$"))
  end
end
function G.layer(avatar, now)
  if not avatar then return end
  local p = wantLayer ~= "-" and wantLayer or nil
  if not p and now < tempUntil then p = BASE_LAYER end
  setLayer(avatar, p)
end
function G.play(avatar, data)
  local name, p = data:match("^([%w_%-]+),(/[%w_/%.%-]+)$")
  if not avatar or not p then return end
  local m = assetOf(p)
  if not m or not m:IsA(class("/Script/Engine.AnimMontage")) then return end
  if wantLayer == "-" then -- bare hands: the upper body slot lives in the base layer
    tempUntil = os.clock() + 1.6
    try(G.layer, avatar, os.clock())
  end
  local target
  for _, b in ipairs(skeletons(avatar)) do
    if b.name == name then target = b.c end
  end
  local anim = ok(target) and target:GetAnimInstance()
  local len = ok(anim) and anim:Montage_Play(m, 1.0, 0, 0.0, true) or 0
  local body = 0
  if len <= 0 or not target:IsVisible() then body = avatar:PlayAnimMontage(m, 1.0, FName("None")) end
  if playLog < 12 then
    playLog = playLog + 1
    log(string.format("animation %s on %s: %.2f, body %.2f", p:match("[^%.]+$"), name, len, body))
  end
end

-- ---------- receiver ----------
local want, wantLights, shown, shownLights, spawned, lamps, forAvatar = "-", "-", nil, nil, {}, {}, nil
local function clear(list)
  for _, a in ipairs(list) do
    try(function() if ok(a) and not a:IsActorBeingDestroyed() then a:K2_DestroyActor() end end)
  end
end
function G.receive(t, data)
  if #data > 20000 then return end
  if t == "B" then
    if data == "-" or data:match("^/Game/[%w_/%.%-]+_C$") then wantLayer = data end
  elseif t == "A" then want = data elseif t == "J" then wantLights = data end
end
function G.parse(s)
  local out = {}
  if s == "-" then return out end
  for e in s:gmatch("[^|]+") do
    local f = {}
    for v in (e .. ","):gmatch("([^,]*),") do f[#f + 1] = v end
    out[#out + 1] = f
  end
  return out
end
local function numbers(f, from, to)
  local o = {}
  for i = from, to do
    local n = tonumber(f[i])
    if not n or n ~= n or n < -1e6 or n > 1e6 then return end
    o[#o + 1] = n
  end
  return o
end
local function asset(p)
  if not p:match("^/[%w_/%.%-:]+$") or not (p:find("^/Game/") or p:find("^/Engine/")) then return end
  local o = StaticFindObject(p)
  if not ok(o) then
    LoadAsset(p)
    o = StaticFindObject(p)
  end
  if ok(o) then return o end
end
assetOf = asset
local HANDS = { "hand_r", "r_hand", "Hand_R", "RightHand" }
local function build(avatar, world)
  local body = avatar.Mesh
  for _, f in ipairs(G.parse(want)) do
    if #spawned >= 24 then break end
    try(function()
      local v = numbers(f, 4, 12)
      local mesh = v and f[2] and asset(f[2])
      if not mesh then return end
      -- spawned at the relative position and attached keeping it: the functions that set a relative transform
      -- output an FHitResult, which is not safe from Lua
      local rot = Rot.make(v[4], v[5], v[6])
      if math.abs(v[1]) + math.abs(v[2]) + math.abs(v[3]) > 1000 then return end
      local a, c
      if f[1] == "s" then
        a = world:SpawnActor(class("/Script/Engine.StaticMeshActor"), { X = v[1], Y = v[2], Z = v[3] }, rot)
        if not ok(a) then return end
        c = a.StaticMeshComponent
        c:SetMobility(2)
        c:SetStaticMesh(mesh)
      else
        a = world:SpawnActor(class("/Script/Engine.SkeletalMeshActor"), { X = v[1], Y = v[2], Z = v[3] }, rot)
        if not ok(a) then return end
        c = a.SkeletalMeshComponent
        c:SetSkinnedAssetAndUpdate(mesh, true)
      end
      spawned[#spawned + 1] = a
      a:SetActorEnableCollision(false)
      local socket
      if f[3] and f[3] ~= "None" and f[3]:match("^[%w_%-%. ]+$") and body:DoesSocketExist(FName(f[3])) then socket = f[3] end
      if not socket then
        for _, n in ipairs(HANDS) do
          if body:DoesSocketExist(FName(n)) then socket = n; break end
        end
      end
      c:K2_AttachToComponent(body, FName(socket or "None"), 0, 0, 1, false)
      if v[7] > 0.01 and v[7] < 20 then a:SetActorScale3D({ X = v[7], Y = v[8], Z = v[9] }) end
    end)
  end
  log(string.format("avatar equipment shown: %d meshes", #spawned))
end
local function buildLights(avatar, world)
  for _, f in ipairs(G.parse(wantLights)) do
    if #lamps >= 4 then break end
    try(function()
      local v = numbers(f, 2, 9)
      if not v then return end
      local spot = f[1] == "spot"
      local loc = avatar:K2_GetActorLocation()
      local a = world:SpawnActor(class(spot and "/Script/Engine.SpotLight" or "/Script/Engine.PointLight"),
        { X = loc.X, Y = loc.Y, Z = loc.Z }, Rot.make(0, 0, 0))
      if not ok(a) then return end
      lamps[#lamps + 1] = a
      local c = spot and a.SpotLightComponent or a.PointLightComponent
      c:SetMobility(2)
      c.IntensityUnits = math.max(0, math.min(4, math.floor(v[2])))
      c:SetIntensity(math.min(v[1], 1e6))
      c:SetAttenuationRadius(math.min(v[3], 20000))
      if spot then
        c:SetOuterConeAngle(math.min(v[5], 80))
        c:SetInnerConeAngle(math.min(v[4], 80))
      end
      local function lin(x) return (math.max(0, math.min(255, x)) / 255) ^ 2.2 end -- FColor is sRGB, SetLightColor wants linear
      c:SetLightColor({ R = lin(v[6]), G = lin(v[7]), B = lin(v[8]), A = 1 }, true)
    end)
  end
  log(string.format("avatar lights: %d", #lamps))
end
-- every tick: rebuild when something changed, keep the lights on the avatar's head
function G.show(avatar, world, aim)
  local addr = avatar and avatar:GetAddress()
  if addr ~= forAvatar then
    clear(spawned)
    clear(lamps)
    spawned, lamps, shown, shownLights, forAvatar = {}, {}, nil, nil, addr
  end
  if not avatar then return end
  try(G.layer, avatar, os.clock())
  if shown ~= want then
    shown = want
    clear(spawned)
    spawned = {}
    if want ~= "-" then try(build, avatar, world) end
  end
  if shownLights ~= wantLights then
    shownLights = wantLights
    clear(lamps)
    lamps = {}
    if wantLights ~= "-" then try(buildLights, avatar, world) end
  end
  if #lamps > 0 then
    local p = avatar:K2_GetActorLocation()
    local yaw, pitch = aim and aim.yaw or Rot.w(avatar:K2_GetActorRotation()), aim and aim.pitch or 0
    local x = G.axes(pitch, yaw, 0)
    for _, a in ipairs(lamps) do
      try(function()
        if ok(a) then a:K2_TeleportTo({ X = p.X + x[1] * 45, Y = p.Y + x[2] * 45, Z = p.Z + 65 + x[3] * 45 }, Rot.make(pitch, yaw, 0)) end
      end)
    end
  end
end
function G.drop() -- new world: the old actors are gone with it
  want, wantLights, shown, shownLights, spawned, lamps, forAvatar = "-", "-", nil, nil, {}, {}, nil
  wantLayer, linked, linkedOf, tempUntil = "-", nil, nil, 0
  G.reset()
end

return G
