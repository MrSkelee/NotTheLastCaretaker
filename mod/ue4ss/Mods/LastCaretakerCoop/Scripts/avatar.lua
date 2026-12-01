-- The Last Caretaker Co-op - unofficial multiplayer mod, MIT license
-- The avatar is a whole game character with its own health, survival needs and ragdoll. If it "dies" on this PC the
-- body falls away and stays behind while the actor (and the name above it) keeps moving: the player becomes invisible.
local A = {}
local state
local function ok(o) return type(o) == "userdata" and o:IsValid() end
local function log(s) print("[Gear] " .. s .. "\n") end
local function soft(f) pcall(f) end
local NONE
local function none() NONE = NONE or FName("None") return NONE end

function A.prepare(a)
  soft(function() a.bCanBeDamaged = false end)
  soft(function() if ok(a.SurvivalComponent) then a.SurvivalComponent:SetComponentTickEnabled(false) end end)
  state = nil
end
local function bodies(a)
  local out = {}
  local function one(c)
    if type(c) == "userdata" and c:type() == "RemoteUnrealParam" then c = c:get() end
    if ok(c) and c:IsVisible() and not c.bHiddenInGame and ok(c.SkinnedAsset) then out[#out + 1] = c end
  end
  local list = a:K2_GetComponentsByClass(StaticFindObject("/Script/Engine.SkeletalMeshComponent"))
  if type(list) == "table" then for _, c in pairs(list) do one(c) end
  else list:ForEach(function(_, c) one(c) end) end
  return out
end
local function refill(a)
  local m = a.PlayerModuleComponent
  if not ok(m) then return end
  local max = m:GetMaxResourceAmount(0)
  local have = m:GetResourceAmount(0)
  if max > 0 and have < max * 0.6 then m:ForceAddResource(0, max - have) end
end
-- nil = fine; otherwise the reason why the avatar must be built again
function A.check(a, now)
  if not ok(a) or a:IsActorBeingDestroyed() then return end
  local addr = a:GetAddress()
  if not state or state.addr ~= addr then state = { addr = addr, born = now, next = now + 2, fuel = now } end
  local s = state
  if now < s.next then return end
  s.next = now + 1
  if now >= s.fuel then
    s.fuel = now + 10
    soft(function() refill(a) end)
    soft(function() a.bCanBeDamaged = false end)
  end
  if a.bHidden then
    a:SetActorHiddenInGame(false)
    log("avatar was hidden: shown again")
  end
  local alive = true
  soft(function() alive = a:IsAlive() end)
  if alive == false then return "dead" end
  if not s.parts then
    s.parts = bodies(a)
    return
  end
  local l = a:K2_GetActorLocation()
  for _, c in ipairs(s.parts) do
    if not ok(c) then return "body lost" end
    if c:IsSimulatingPhysics(none()) then return "ragdoll" end
    local q = c:K2_GetComponentLocation()
    if math.abs(q.X - l.X) + math.abs(q.Y - l.Y) + math.abs(q.Z - l.Z) > 450 then return "body left behind" end
    if not c:IsVisible() or c.bHiddenInGame then
      s.fixes = (s.fixes or 0) + 1
      if s.fixes > 6 then return "body hidden" end
      c:SetVisibility(true, false)
      c:SetHiddenInGame(false, false)
      log("avatar body was hidden: shown again")
    end
  end
end
-- not more than one rebuild every 5 s, and one every 30 s if it keeps happening
local last, count = -100, 0
function A.mayRebuild(now)
  if now - last > 120 then count = 0 end
  if now - last < (count >= 4 and 30 or 5) then return false end
  last, count = now, count + 1
  return true
end
function A.forget() state = nil end
return A
