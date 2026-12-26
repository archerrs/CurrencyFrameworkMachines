-- CurrencyFrameworkMachines
-- Extends the Tier 1 and Tier 2 money counters so their denomination button and
-- filter understand the banknotes that the Currency Framework adds to the
-- native currencies (e.g. USD 2/5, EUR 5/10/200). The framework itself already
-- extends the Tier 3 counter and the coin sorter; this mod does the same for the
-- older machines, using the same hook style, WITHOUT editing any framework file.
local H = require('UEHelpers')

local function log(s) print('[CFMachinesExt] ' .. tostring(s) .. '\n') end
local function valid(o) return o ~= nil and o.IsValid ~= nil and o:IsValid() end
local function unwrap(v)
 if type(v) == 'userdata' or (type(v) == 'table' and type(v.type) == 'function') then
  local ok, t = pcall(function() return v:type() end)
  if ok and (t == 'RemoteUnrealParam' or t == 'LocalUnrealParam') then return v:get() end
 end
 return v
end
local function tagName(v)
 v = unwrap(v); if v == nil then return '' end
 local ok, s = pcall(function() return v.TagName:ToString() end)
 return ok and s or ''
end

-- ---------------------------------------------------------------- settings
-- Machines to extend. `vanilla` is how many denominations the stock machine
-- knows; a machine is only touched when the framework data has MORE than that.
local MACHINES = {
 {class = 'BP_MoneyCounter',             code = 'USD', vanilla = 4},
 {class = 'BP_MoneyCounterTier2',        code = 'USD', vanilla = 4},
 {class = 'BP_MoneyCounterTier2_Euro',   code = 'EUR', vanilla = 3},
 {class = 'BP_MoneyCounterTier2_Yen',    code = 'JPY', vanilla = 3},
 {class = 'BP_MoneyCounterTier2_Pounds', code = 'GBP', vanilla = 4},
}
local OBJECTS = '/Game/Core/Objects/'
local SCREEN = '/Game/Core/UI/3D/W_MoneyCounterScreen.W_MoneyCounterScreen_C'
local LIB = '/Game/Core/Objects/System/FL_InteractiveObject.FL_InteractiveObject_C'

-- ----------------------------------------------------------- object keeping
-- Same trick as the framework: UE4SS keeps callback metadata outside Unreal's GC
-- graph, so hold the reflected objects in a rooted ObjectLibrary.
local owner
local keep = {}
local function retain(o)
 if not valid(owner) then
  local cls = StaticFindObject('/Script/Engine.ObjectLibrary')
  owner = StaticConstructObject(cls, cls:GetOuter(), FName('CurrencyFrameworkMachinesReferences'), 0, 0x40000000)
  owner.bUseWeakReferences = false
 end
 for i = 1, owner.Objects:GetArrayNum() do
  if owner.Objects[i]:GetAddress() == o:GetAddress() then return o end
 end
 owner.Objects[owner.Objects:GetArrayNum() + 1] = o
 return o
end
local cache = {}
local function load(path)
 if valid(cache[path]) then return cache[path] end
 local o = StaticFindObject(path)
 if not valid(o) and path:match('_C$') then
  local k = H.GetKismetSystemLibrary()
  o = k:LoadClassAsset_Blocking(k:Conv_SoftClassPathToSoftClassRef(k:MakeSoftClassPath(path)))
 end
 if not valid(o) then return nil end
 cache[path] = retain(o)
 return cache[path]
end
local function hook(path, cb)
 local fn = StaticFindObject(path)
 if not valid(fn) then return false end
 retain(fn)
 keep[#keep + 1] = {fn = fn, cb = cb}
 RegisterHook(path, cb)
 return true
end

-- One driver for delayed work (adding delayed actions from inside a hook
-- callback is unsafe in some UE4SS builds, so tasks are queued here).
local queue = {}
local function later(frames, fn) queue[#queue + 1] = {left = frames, fn = fn} end
LoopInGameThreadAfterFrames(1, function()
 local current = queue; queue = {}
 for _, task in ipairs(current) do
  task.left = task.left - 1
  if task.left <= 0 then
   local ok, err = xpcall(task.fn, debug.traceback)
   if not ok then log('task failed: ' .. tostring(err)) end
  else queue[#queue + 1] = task end
 end
end)

-- ------------------------------------------------- framework denomination data
local source = debug.getinfo(1, 'S').source:gsub('^@', ''):gsub('\\', '/')
local modsRoot = assert(source:match('^(.*)/CurrencyFrameworkMachines/Scripts/main.lua$'), 'path')
local cfRoot = modsRoot .. '/CurrencyFramework'

-- Loaded project ids listed by the framework.
local function projectIds()
 local ids = {}
 local f = io.open(cfRoot .. '/project-status.tsv', 'r')
 if not f then return ids end
 for line in f:lines() do
  local id, status = line:match('^([%w_%-]+)%s+(%S+)')
  if id and status == 'Loaded' then ids[#ids + 1] = id end
 end
 f:close()
 return ids
end

-- Builds the ascending list of counter denominations for a native currency,
-- exactly like the framework (one entry per value, rare variants collapsed).
local packs = {}
local function packFor(code)
 if packs[code] ~= nil then return packs[code] or nil end
 for _, id in ipairs(projectIds()) do
  local path = cfRoot .. '/Projects/' .. id .. '/CurrencyPacks/Native' .. code .. '/currency.lua'
  local chunk = loadfile(path)
  if chunk then
   local ok, p = pcall(chunk)
   if ok and type(p) == 'table' and p.native and p.code == code then
    local byValue, byTag, list = {}, {}, {}
    for _, d in ipairs(p.denominations) do
     byTag[d.tag] = d.value
     if not d.collectible or not byValue[d.value] then byValue[d.value] = d end
    end
    for value in pairs(byValue) do list[#list + 1] = value end
    table.sort(list)
    packs[code] = {code = code, tag = p.tag, values = list, byTag = byTag}
    return packs[code]
   end
  end
 end
 packs[code] = false
 return nil
end

-- --------------------------------------------------------- state -> tag query
local lib
local query
local function tagOfState(id, world)
 local previous = query
 local request = {}
 query = request
 local ok, err = pcall(function() lib:GetDenominationFromState(id, world, {}, {}) end)
 query = previous
 if not ok then log('GetDenominationFromState failed: ' .. tostring(err)); return nil end
 if request.valid then return request.tag end
 return nil
end

-- ------------------------------------------------------------- machine logic
-- Index 0 = highest denomination ... index N-1 = lowest, index N = all (value 0),
-- the same cycle order the framework uses for the Tier 3 counter.
local function settingValue(p, index)
 local n = #p.values
 index = index % (n + 1)
 if index == n then return 0 end
 return p.values[n - index]
end

local screenClass
local function refreshScreen(actor, p)
 local ok, err = pcall(function()
  if not valid(screenClass) then screenClass = load(SCREEN) end
  if not valid(screenClass) then return end
  local value = settingValue(p, actor.DenominationSettingIndex)
  local components = FindAllOf('WidgetComponent') or {}
  for _, comp in ipairs(components) do
   if valid(comp) and comp:GetOwner():GetAddress() == actor:GetAddress() then
    local w = comp:GetWidget()
    if valid(w) and w:IsA(screenClass) then
     w:SetValueSetting(value)
     comp:RequestRenderUpdate()
    end
   end
  end
 end)
 if not ok then log('screen refresh failed: ' .. tostring(err)) end
end

local states = {}
local function install(spec, p)
 local path = OBJECTS .. spec.class .. '.' .. spec.class .. '_C:'
 if not load(OBJECTS .. spec.class .. '.' .. spec.class .. '_C') then
  log('class not found: ' .. spec.class); return
 end
 local installed = {}

 if hook(path .. 'GetDenominationSetting', function(context, out)
  local a = unwrap(context)
  if valid(a) then out:set(settingValue(p, a.DenominationSettingIndex)) end
 end) then installed[#installed + 1] = 'GetDenominationSetting' end

 -- Some Tier 2 variants name the filter with spaces.
 local filter = function(context, id, out)
  local a = unwrap(context)
  if not valid(a) then return end
  local tag = tagOfState(unwrap(id), a:GetWorld())
  local value = tag and p.byTag[tag]
  local want = settingValue(p, a.DenominationSettingIndex)
  out:set(value ~= nil and (want == 0 or value == want))
 end
 for _, name in ipairs({'MatchesDenominationFilter', 'Matches Denomination Filter'}) do
  if hook(path .. name, filter) then installed[#installed + 1] = name end
 end

 hook(path .. 'HandleDenominationSetting', function(context)
  local a = unwrap(context)
  if not valid(a) then return end
  -- Vanilla already advanced the index inside its own fixed-size cycle. Redo it
  -- inside the full cycle, starting from the index before the press.
  local s = states[a:GetAddress()]
  if not s then s = {index = a.DenominationSettingIndex}; states[a:GetAddress()] = s end
  s.index = (s.index % (#p.values + 1) + 1) % (#p.values + 1)
  a.DenominationSettingIndex = s.index
  refreshScreen(a, p)
 end)
 installed[#installed + 1] = 'HandleDenominationSetting'

 hook(path .. 'Initialize', function(context)
  local a = unwrap(context)
  if not valid(a) then return end
  states[a:GetAddress()] = {index = a.DenominationSettingIndex % (#p.values + 1)}
  later(60, function() if valid(a) then refreshScreen(a, p) end end)
 end)
 hook(path .. 'Deinitialize', function(context)
  local a = unwrap(context)
  if valid(a) then states[a:GetAddress()] = nil end
 end)

 log(spec.class .. ': ' .. spec.code .. ' cycle ' .. table.concat(p.values, ',') .. ',all  hooks=' .. table.concat(installed, '/'))
end

-- --------------------------------------------------------------------- start
local started = false
local waited = 0
LoopInGameThreadAfterFrames(120, function()
 if started then return true end
 local gi = H.GetGameInstance()
 if not valid(gi) then return false end
 -- Wait until the framework has finished starting (it writes this file last).
 waited = waited + 1
 if #projectIds() == 0 then
  if waited > 30 then log('Currency Framework has no loaded project; nothing to do.'); started = true; return true end
  return false
 end
 started = true
 local ok, err = xpcall(function()
  lib = load(LIB):GetCDO()
  RegisterHook(LIB .. ':GetDenominationFromState', function(_, id, world, validParam, denomination)
   if query then query.valid = unwrap(validParam); query.tag = tagName(denomination) end
  end)
  local count = 0
  for _, spec in ipairs(MACHINES) do
   local p = packFor(spec.code)
   if p and #p.values > spec.vanilla then install(spec, p); count = count + 1 end
  end
  log('ready: ' .. count .. ' machine class(es) extended')
 end, debug.traceback)
 if not ok then log('DISABLED: ' .. tostring(err)) end
 return true
end)
