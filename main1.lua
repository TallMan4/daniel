-- main.lua : Pichus V4
local Options = ...
Options = type(Options) == "table" and Options or {}

local env = (getgenv and getgenv()) or _G
if env.__MyHub then pcall(env.__MyHub.Unload) end

local Config = { Closet = Options.Closet == true, Premium = Options.Premium == true }

local Players         = game:GetService("Players")
local RunService      = game:GetService("RunService")
local UIS             = game:GetService("UserInputService")
local StarterGui      = game:GetService("StarterGui")
local Lighting        = game:GetService("Lighting")
local GuiService      = game:GetService("GuiService")
local TeleportService = game:GetService("TeleportService")
local HttpService     = game:GetService("HttpService")
local LP              = Players.LocalPlayer

local BG  = Color3.fromRGB(24, 24, 24)
local ROW = Color3.fromRGB(32, 32, 32)
local TXT = Color3.fromRGB(210, 210, 210)
local DIM = Color3.fromRGB(110, 110, 110)
local THEME_ORDER = { "Blue", "Teal", "Pink", "Purple", "Green" }
local THEMES = {
    Blue   = Color3.fromRGB(60, 130, 255),
    Teal   = Color3.fromRGB(0, 150, 130),
    Pink   = Color3.fromRGB(255, 120, 190),
    Purple = Color3.fromRGB(150, 110, 255),
    Green  = Color3.fromRGB(60, 200, 110),
}

local function mk(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    o.Parent = parent
    return o
end

-- settings (saved to the executor workspace if writefile exists) -----------
local SFILE = "PichusV4_settings.json"
local Saved = {}
if isfile and readfile then
    pcall(function()
        if isfile(SFILE) then Saved = HttpService:JSONDecode(readfile(SFILE)) end
    end)
end
if type(Saved) ~= "table" then Saved = {} end

local function initValues(def, saved)
    def.Values, def.Show = def.Values or {}, def.Show or {}
    for _, o in ipairs(def.Options or {}) do
        local d = o.Default
        if d == nil and o.Type == "Cycle" then d = o.List[1] end
        def.Values[o.Name] = d
    end
    if type(saved) == "table" then
        for k, v in pairs(saved) do
            if def.Values[k] ~= nil and type(v) == type(def.Values[k]) then def.Values[k] = v end
        end
    end
end

local GuiS = { Options = {
    { Name = "Blur background", Type = "Toggle", Default = true },
    { Name = "Blur intensity",  Type = "Slider", Min = 0, Max = 30, Default = 12 },
    { Name = "Theme",           Type = "Cycle",  List = THEME_ORDER, Default = "Blue" },
} }
local TextS = { Options = {
    { Name = "Sort",        Type = "Cycle",  List = { "Length", "Alphabet" }, Default = "Length" },
    { Name = "Watermark",   Type = "Toggle", Default = true },
    { Name = "Shadow",      Type = "Toggle", Default = true },
    { Name = "Hide render", Type = "Toggle", Default = false },
} }
local OverS = { Options = {
    { Name = "Text GUI",    Type = "Toggle", Default = true },
    { Name = "Target Info", Type = "Toggle", Default = true },
    { Name = "Keybinds",    Type = "Toggle", Default = false },
} }
initValues(GuiS, Saved.Gui)
initValues(TextS, Saved.Text)
initValues(OverS, Saved.Over)

-- Hub --------------------------------------------------------------------
local Hub = { Modules = {}, Connections = {}, Config = Config, Quiet = false, Binds = {}, Favs = {} }
local ui = { conns = {}, rows = {}, menuVisible = true }

if type(Saved.Binds) == "table" then
    for n, k in pairs(Saved.Binds) do
        local ok, kc = pcall(function() return Enum.KeyCode[k] end)
        if ok and kc then Hub.Binds[n] = kc end
    end
end
if type(Saved.Favs) == "table" then
    for n, v in pairs(Saved.Favs) do if v == true then Hub.Favs[n] = true end end
end

local function saveSettings()
    if not writefile then return end
    local data = { Gui = GuiS.Values, Text = TextS.Values, Over = OverS.Values, Binds = {}, Favs = Hub.Favs }
    for n, k in pairs(Hub.Binds) do data.Binds[n] = k.Name end
    pcall(writefile, SFILE, HttpService:JSONEncode(data))
end

function Hub.Notify(title, text, duration)
    if Config.Closet or Hub.Quiet then return end
    pcall(function()
        StarterGui:SetCore("SendNotification", {
            Title = tostring(title), Text = tostring(text), Duration = duration or 4,
        })
    end)
end

local function cleanup(def)
    for _, j in ipairs(def.Jan) do
        local t = typeof(j)
        if t == "RBXScriptConnection" then j:Disconnect()
        elseif t == "Instance" then j:Destroy()
        elseif t == "function" then pcall(j) end
    end
    table.clear(def.Jan)
end

local function module(def)
    def.Jan = {}
    initValues(def, (Saved.Mods or {})[def.Name])
    def.Bind  = function(signal, fn) local c = signal:Connect(fn) table.insert(def.Jan, c) return c end
    def.Track = function(x) table.insert(def.Jan, x) return x end
    Hub.Modules[def.Name] = { impl = def, on = false }
    return def
end

local function na(name, category, reason)
    module({ Name = name, Category = category, Unavailable = reason })
end

function Hub.Set(name, state)
    local m = Hub.Modules[name]
    if not m or m.on == state then return end
    local def = m.impl
    if def.Unavailable then
        warn(("[PichusV4] %s unavailable: %s"):format(name, def.Unavailable))
        Hub.Notify(name, "unavailable: " .. def.Unavailable, 4)
        return
    end
    if state then
        local ok, err = pcall(def.Enable, def)
        if not ok then
            cleanup(def)
            warn("[PichusV4] " .. name .. " failed: " .. tostring(err))
            Hub.Notify(name, "error: " .. tostring(err), 5)
            return
        end
        m.on = true
    else
        if def.Disable then pcall(def.Disable, def) end
        cleanup(def)
        m.on = false
    end
    Hub.Notify(name, state and "enabled" or "disabled", 2)
    if Hub.OnState then pcall(Hub.OnState, name) end
end

local function bind(signal, fn) local c = signal:Connect(fn) table.insert(Hub.Connections, c) return c end

-- containers: Fx (screen effects) and Root (3D adornments live next to it) --
local function attach(inst)
    local candidates = {}
    if gethui then
        local ok, h = pcall(gethui)
        if ok and h then table.insert(candidates, h) end
    end
    local okCg, cg = pcall(function() return game:GetService("CoreGui") end)
    if okCg and cg then table.insert(candidates, cg) end
    local pg = LP and LP:FindFirstChildOfClass("PlayerGui")
    if pg then table.insert(candidates, pg) end
    for _, parent in ipairs(candidates) do
        local ok = pcall(function() inst.Parent = parent end)
        if ok and inst.Parent == parent then return parent end
    end
    return nil
end

local fxGui = mk("ScreenGui", { Name = "PichusV4Fx", ResetOnSpawn = false, DisplayOrder = 998, IgnoreGuiInset = true })
Hub.Root = attach(fxGui)
if not Hub.Root then
    fxGui:Destroy()
    error("[PichusV4] no parent accepted the GUI (gethui, CoreGui and PlayerGui all refused)")
end
Hub.Fx = fxGui

function Hub.Unload()
    Hub.Quiet, Hub.OnState = true, nil
    for name, m in pairs(Hub.Modules) do if m.on then Hub.Set(name, false) end end
    for _, c in ipairs(Hub.Connections) do pcall(c.Disconnect, c) end
    table.clear(Hub.Connections)
    for _, c in ipairs(ui.conns) do pcall(c.Disconnect, c) end
    table.clear(ui.conns)
    if Hub.Blur then Hub.Blur:Destroy() Hub.Blur = nil end
    if Hub.Gui then Hub.Gui:Destroy() Hub.Gui = nil end
    if Hub.Fx then Hub.Fx:Destroy() Hub.Fx = nil end
    env.__MyHub = nil
end
env.__MyHub = Hub

-- helpers ----------------------------------------------------------------
local function myRoot() local c = LP.Character return c and c:FindFirstChild("HumanoidRootPart") end
local function myHum()  local c = LP.Character return c and c:FindFirstChildOfClass("Humanoid") end
local function myTool() local c = LP.Character return c and c:FindFirstChildOfClass("Tool") end

local function rayParams()
    local p = RaycastParams.new()
    p.FilterType = Enum.RaycastFilterType.Exclude
    p.FilterDescendantsInstances = { LP.Character }
    return p
end

local function eachTarget(fn) -- fn(player, character, root, humanoid) for living other players
    for _, p in ipairs(Players:GetPlayers()) do
        local c = p ~= LP and p.Character
        if c then
            local r, h = c:FindFirstChild("HumanoidRootPart"), c:FindFirstChildOfClass("Humanoid")
            if r and h and h.Health > 0 then fn(p, c, r, h) end
        end
    end
end

local function nearest(maxDist)
    local r = myRoot()
    if not r then return nil end
    local best, bestD
    eachTarget(function(_, _, tr)
        local d = (tr.Position - r.Position).Magnitude
        if d <= maxDist and (not bestD or d < bestD) then best, bestD = tr, d end
    end)
    return best, bestD
end

local function canSee(part)
    local cam = workspace.CurrentCamera
    if not cam then return false end
    local hit = workspace:Raycast(cam.CFrame.Position, part.Position - cam.CFrame.Position, rayParams())
    return hit == nil or hit.Instance:IsDescendantOf(part.Parent)
end

local function perPlayerFx(self, build, update, interval)
    local objs, acc = {}, 0
    local function drop(p)
        local o = objs[p]
        if o then o.obj:Destroy() objs[p] = nil end
    end
    self.Bind(RunService.Heartbeat, function(dt)
        acc += dt
        if acc < interval then return end
        acc = 0
        local seen = {}
        for _, p in ipairs(Players:GetPlayers()) do
            local c = p ~= LP and p.Character
            if c and c.Parent then
                seen[p] = true
                local o = objs[p]
                if o and (o.char ~= c or not o.obj.Parent) then drop(p) o = nil end
                if not o then
                    local obj = build(c, p)
                    if obj then objs[p] = { obj = obj, char = c } end
                elseif update then
                    update(c, p, o.obj)
                end
            end
        end
        for p in pairs(objs) do if not seen[p] then drop(p) end end
    end)
    table.insert(self.Jan, function() for p in pairs(objs) do drop(p) end end)
end

local function walkSpeedModule(name, category, min, max, default)
    module({
        Name = name, Category = category,
        Options = { { Name = "Speed", Type = "Slider", Min = min, Max = max, Default = default } },
        Enable = function(self)
            local h = myHum()
            self.orig = h and h.WalkSpeed or 16
            self.Bind(RunService.Heartbeat, function()
                local hh = myHum()
                if hh then hh.WalkSpeed = self.Values.Speed end
            end)
        end,
        Disable = function(self)
            local h = myHum()
            if h and self.orig then h.WalkSpeed = self.orig end
        end,
    })
end

local function accent() return THEMES[GuiS.Values.Theme] or THEMES.Blue end

-- COMBAT -----------------------------------------------------------------
module({
    Name = "AimAssist", Category = "Combat",
    Options = {
        { Name = "Aim speed",          Type = "Slider", Min = 1, Max = 20, Default = 6 },
        { Name = "Distance",           Type = "Slider", Min = 1, Max = 30, Default = 30 },
        { Name = "Max angle",          Type = "Slider", Min = 1, Max = 180, Default = 70 },
        { Name = "Click aim",          Type = "Toggle", Default = true },
        { Name = "Require mouse down", Type = "Toggle", Default = false },
        { Name = "Aim part",           Type = "Cycle",  List = { "Head", "HumanoidRootPart" }, Default = "Head" },
    },
    Enable = function(self)
        local lastClick = -10
        self.Bind(UIS.InputBegan, function(i)
            if i.UserInputType == Enum.UserInputType.MouseButton1 then lastClick = os.clock() end
        end)
        self.Bind(RunService.RenderStepped, function(dt)
            local cam, r = workspace.CurrentCamera, myRoot()
            if not cam or not r then return end
            local V = self.Values
            if V["Click aim"] and os.clock() - lastClick > 0.4 then return end
            if V["Require mouse down"] and not UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then return end
            local best, bestAngle
            eachTarget(function(_, c, tr)
                local part = c:FindFirstChild(V["Aim part"]) or tr
                local to = part.Position - cam.CFrame.Position
                if to.Magnitude > V.Distance then return end
                local ang = math.deg(math.acos(math.clamp(cam.CFrame.LookVector:Dot(to.Unit), -1, 1)))
                if ang <= V["Max angle"] and (not bestAngle or ang < bestAngle) then best, bestAngle = part, ang end
            end)
            if best then
                local goal = CFrame.lookAt(cam.CFrame.Position, best.Position)
                cam.CFrame = cam.CFrame:Lerp(goal, 1 - math.exp(-V["Aim speed"] * dt))
            end
        end)
    end,
})

module({
    Name = "AutoClicker", Category = "Combat",
    Options = { { Name = "CPS", Type = "Slider", Min = 1, Max = 20, Default = 10 } },
    Enable = function(self)
        local acc = 0
        self.Bind(RunService.Heartbeat, function(dt)
            acc += dt
            if acc < 1 / self.Values.CPS then return end
            acc = 0
            if UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
                local t = myTool()
                if t then t:Activate() end
            end
        end)
    end,
})

module({
    Name = "Reach", Category = "Combat", -- only helps touch-based melee tools that use the Handle
    Options = { { Name = "Reach", Type = "Slider", Min = 1, Max = 22, Default = 10 } },
    Enable = function(self)
        self.saved = {}
        self.Bind(RunService.Heartbeat, function()
            local t = myTool()
            local h = t and t:FindFirstChild("Handle")
            if h and h:IsA("BasePart") then
                if not self.saved[h] then self.saved[h] = { h.Size, h.Massless } end
                local s = self.Values.Reach
                h.Size, h.Massless = Vector3.new(s, s, s), true
            end
        end)
    end,
    Disable = function(self)
        for h, v in pairs(self.saved or {}) do
            if h.Parent then h.Size, h.Massless = v[1], v[2] end
        end
        self.saved = nil
    end,
})

walkSpeedModule("Sprint", "Combat", 16, 32, 20)

module({
    Name = "TriggerBot", Category = "Combat", -- swings when your cursor is over a player
    Options = { { Name = "Distance", Type = "Slider", Min = 1, Max = 22, Default = 18 } },
    Enable = function(self)
        local mouse, last = LP:GetMouse(), 0
        self.Bind(RunService.Heartbeat, function()
            local now = os.clock()
            if now - last < 0.1 then return end
            local tgt = mouse.Target
            local model = tgt and tgt:FindFirstAncestorOfClass("Model")
            local pl = model and Players:GetPlayerFromCharacter(model)
            local r, tr = myRoot(), model and model:FindFirstChild("HumanoidRootPart")
            local th = model and model:FindFirstChildOfClass("Humanoid")
            if pl and pl ~= LP and r and tr and th and th.Health > 0
                and (tr.Position - r.Position).Magnitude <= self.Values.Distance then
                local t = myTool()
                if t then last = now t:Activate() end
            end
        end)
    end,
})

module({
    Name = "Velocity", Category = "Combat", -- heuristic: scales sudden horizontal velocity spikes (knockback)
    Options = {
        { Name = "Horizontal", Type = "Slider", Min = 0, Max = 100, Default = 0 },
        { Name = "Vertical",   Type = "Slider", Min = 0, Max = 100, Default = 100 },
    },
    Enable = function(self)
        local prev = Vector3.zero
        self.Bind(RunService.Heartbeat, function()
            local r = myRoot()
            if not r then return end
            local v = r.AssemblyLinearVelocity
            local d = v - prev
            if Vector3.new(d.X, 0, d.Z).Magnitude > 25 then
                local h, vt = self.Values.Horizontal / 100, self.Values.Vertical / 100
                r.AssemblyLinearVelocity = Vector3.new(prev.X + d.X * h, prev.Y + d.Y * vt, prev.Z + d.Z * h)
            end
            prev = r.AssemblyLinearVelocity
        end)
    end,
})

-- BLATANT ----------------------------------------------------------------
module({
    Name = "AntiFall", Category = "Blatant", -- teleports back to your last grounded spot after a long drop
    Options = { { Name = "Drop", Type = "Slider", Min = 20, Max = 200, Default = 60 } },
    Enable = function(self)
        local safe
        self.Bind(RunService.Heartbeat, function()
            local r, h = myRoot(), myHum()
            if not r or not h then return end
            if h.FloorMaterial ~= Enum.Material.Air then
                safe = r.Position
            elseif safe and r.Position.Y < safe.Y - self.Values.Drop and r.AssemblyLinearVelocity.Y < -20 then
                r.AssemblyLinearVelocity = Vector3.zero
                r.CFrame = CFrame.new(safe + Vector3.new(0, 5, 0))
            end
        end)
    end,
})

local function flyModule(name)
    module({
        Name = name, Category = "Blatant",
        Options = {
            { Name = "Speed",    Type = "Slider", Min = 10, Max = 120, Default = 40 },
            { Name = "Vertical", Type = "Slider", Min = 10, Max = 100, Default = 40 },
        },
        Enable = function(self)
            self.Bind(RunService.Heartbeat, function()
                local r, h = myRoot(), myHum()
                if not r or not h then return end
                local dir = h.MoveDirection * self.Values.Speed
                local y = 0
                if UIS:IsKeyDown(Enum.KeyCode.Space) then y = self.Values.Vertical
                elseif UIS:IsKeyDown(Enum.KeyCode.LeftShift) or UIS:IsKeyDown(Enum.KeyCode.LeftControl) then y = -self.Values.Vertical end
                r.AssemblyLinearVelocity = Vector3.new(dir.X, y, dir.Z)
            end)
        end,
    })
end
flyModule("Fly")
flyModule("InfiniteFly")

module({
    Name = "HighJump", Category = "Blatant",
    Options = { { Name = "Height", Type = "Slider", Min = 30, Max = 150, Default = 80 } },
    Enable = function(self)
        self.Bind(UIS.JumpRequest, function()
            local r = myRoot()
            if r then
                local v = r.AssemblyLinearVelocity
                r.AssemblyLinearVelocity = Vector3.new(v.X, self.Values.Height, v.Z)
            end
        end)
    end,
})

module({
    Name = "HitBoxes", Category = "Blatant",
    Options = { { Name = "Size", Type = "Slider", Min = 2, Max = 22, Default = 8 } },
    Enable = function(self)
        self.saved = {}
        self.Bind(RunService.Heartbeat, function()
            local s = self.Values.Size
            for _, p in ipairs(Players:GetPlayers()) do
                local r = p ~= LP and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
                if r then
                    if not self.saved[r] then self.saved[r] = { r.Size, r.Transparency, r.CanCollide } end
                    r.Size, r.Transparency, r.CanCollide = Vector3.new(s, s, s), 0.7, false
                end
            end
        end)
    end,
    Disable = function(self)
        for r, v in pairs(self.saved or {}) do
            if r.Parent then r.Size, r.Transparency, r.CanCollide = v[1], v[2], v[3] end
        end
        self.saved = nil
    end,
})

module({
    Name = "InfiniteJump", Category = "Blatant",
    Enable = function(self)
        self.Bind(UIS.JumpRequest, function()
            local h = myHum()
            if h then h:ChangeState(Enum.HumanoidStateType.Jumping) end
        end)
    end,
})

-- Killaura: Attack is game-specific (tool swing here, swap for your remote)
local Killaura = {}
function Killaura.Attack(targetCharacter)
    local tool = myTool()
    if tool then tool:Activate() end
end
module({
    Name = "Killaura", Category = "Blatant",
    Options = {
        { Name = "Range",       Type = "Slider", Min = 1, Max = 22, Default = 15 }, -- studs, hard cap 22
        { Name = "CPS",         Type = "Slider", Min = 1, Max = 20, Default = 10 },
        { Name = "Face target", Type = "Toggle", Default = false },
    },
    Enable = function(self)
        local last = 0
        self.Bind(RunService.Heartbeat, function()
            local now = os.clock()
            if now - last < 1 / self.Values.CPS then return end
            local h, r = myHum(), myRoot()
            if not h or not r or h.Health <= 0 then return end
            local t = nearest(self.Values.Range)
            if t then
                last = now
                if self.Values["Face target"] then
                    r.CFrame = CFrame.lookAt(r.Position, Vector3.new(t.Position.X, r.Position.Y, t.Position.Z))
                end
                Killaura.Attack(t.Parent)
            end
        end)
    end,
})

module({
    Name = "LongJump", Category = "Blatant",
    Options = { { Name = "Boost", Type = "Slider", Min = 20, Max = 120, Default = 60 } },
    Enable = function(self)
        self.Bind(UIS.JumpRequest, function()
            local r, h = myRoot(), myHum()
            if not r or not h then return end
            local d = h.MoveDirection.Magnitude > 0 and h.MoveDirection or r.CFrame.LookVector
            r.AssemblyLinearVelocity = d.Unit * self.Values.Boost + Vector3.new(0, 55, 0)
        end)
    end,
})

module({
    Name = "MouseTP", Category = "Blatant", -- Ctrl + Left Click
    Enable = function(self)
        self.Bind(UIS.InputBegan, function(i, gp)
            if gp or i.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
            if not UIS:IsKeyDown(Enum.KeyCode.LeftControl) then return end
            local r, cam = myRoot(), workspace.CurrentCamera
            if not r or not cam then return end
            local m = UIS:GetMouseLocation()
            local ray = cam:ViewportPointToRay(m.X, m.Y)
            local hit = workspace:Raycast(ray.Origin, ray.Direction * 2000, rayParams())
            if hit then r.CFrame = CFrame.new(hit.Position + Vector3.new(0, 4, 0)) end
        end)
    end,
})

module({
    Name = "NoFall", Category = "Blatant", -- only helps if the game's fall damage is velocity-based
    Enable = function(self)
        self.Bind(RunService.Heartbeat, function()
            local r = myRoot()
            if r and r.AssemblyLinearVelocity.Y < -60 then
                local v = r.AssemblyLinearVelocity
                r.AssemblyLinearVelocity = Vector3.new(v.X, -20, v.Z)
            end
        end)
    end,
})

module({
    Name = "Phase", Category = "Blatant",
    Enable = function(self)
        self.saved = {}
        self.Bind(RunService.Stepped, function()
            local c = LP.Character
            if not c then return end
            for _, p in ipairs(c:GetDescendants()) do
                if p:IsA("BasePart") and p.CanCollide then self.saved[p] = true p.CanCollide = false end
            end
        end)
    end,
    Disable = function(self)
        for p in pairs(self.saved or {}) do if p.Parent then p.CanCollide = true end end
        self.saved = nil
    end,
})

walkSpeedModule("Speed", "Blatant", 16, 100, 32)

module({
    Name = "Spider", Category = "Blatant",
    Options = { { Name = "Speed", Type = "Slider", Min = 10, Max = 50, Default = 25 } },
    Enable = function(self)
        self.Bind(RunService.Heartbeat, function()
            local r, h = myRoot(), myHum()
            if not r or not h or h.MoveDirection.Magnitude < 0.1 then return end
            if workspace:Raycast(r.Position, h.MoveDirection.Unit * 2.5, rayParams()) then
                local v = r.AssemblyLinearVelocity
                r.AssemblyLinearVelocity = Vector3.new(v.X, self.Values.Speed, v.Z)
            end
        end)
    end,
})

module({
    Name = "SpinBot", Category = "Blatant",
    Options = { { Name = "Speed", Type = "Slider", Min = 1, Max = 60, Default = 20 } },
    Enable = function(self)
        self.Bind(RunService.Heartbeat, function()
            local r = myRoot()
            if r then r.CFrame = r.CFrame * CFrame.Angles(0, math.rad(self.Values.Speed), 0) end
        end)
    end,
})

module({
    Name = "Swim", Category = "Blatant", -- Space up, LeftShift down; untested outside water
    Enable = function(self)
        self.Bind(RunService.Heartbeat, function()
            local h, r = myHum(), myRoot()
            if not h or not r then return end
            h:ChangeState(Enum.HumanoidStateType.Swimming)
            local up = UIS:IsKeyDown(Enum.KeyCode.Space) and 30 or (UIS:IsKeyDown(Enum.KeyCode.LeftShift) and -30 or 0)
            local v = r.AssemblyLinearVelocity
            r.AssemblyLinearVelocity = Vector3.new(v.X, up, v.Z)
        end)
    end,
    Disable = function()
        local h = myHum()
        if h then h:ChangeState(Enum.HumanoidStateType.GettingUp) end
    end,
})

module({
    Name = "TargetStrafe", Category = "Blatant",
    Options = {
        { Name = "Radius", Type = "Slider", Min = 3, Max = 15, Default = 8 },
        { Name = "Speed",  Type = "Slider", Min = 1, Max = 10, Default = 4 },
    },
    Enable = function(self)
        local angle = 0
        self.Bind(RunService.Heartbeat, function(dt)
            local r = myRoot()
            local t = r and nearest(30)
            if not t then return end
            angle += dt * self.Values.Speed
            local rad = self.Values.Radius
            local pos = Vector3.new(t.Position.X + math.cos(angle) * rad, r.Position.Y, t.Position.Z + math.sin(angle) * rad)
            r.CFrame = CFrame.lookAt(pos, Vector3.new(t.Position.X, r.Position.Y, t.Position.Z))
        end)
    end,
})

-- RENDER -----------------------------------------------------------------
module({
    Name = "Arrows", Category = "Render",
    Enable = function(self)
        local holder = self.Track(mk("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, Hub.Fx))
        local arrows = {}
        self.Bind(RunService.RenderStepped, function()
            local cam = workspace.CurrentCamera
            if not cam then return end
            for _, a in pairs(arrows) do a.Visible = false end
            local size = cam.ViewportSize
            for _, p in ipairs(Players:GetPlayers()) do
                local r = p ~= LP and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
                if r then
                    local a = arrows[p]
                    if not a then
                        a = mk("TextLabel", {
                            Size = UDim2.fromOffset(20, 20), BackgroundTransparency = 1, Text = "▲",
                            TextColor3 = Color3.fromRGB(255, 90, 90), TextSize = 18, Font = Enum.Font.GothamBold,
                            AnchorPoint = Vector2.new(0.5, 0.5),
                        }, holder)
                        arrows[p] = a
                    end
                    local v, on = cam:WorldToViewportPoint(r.Position)
                    if not (on and v.Z > 0) then
                        local rel = cam.CFrame:PointToObjectSpace(r.Position)
                        local dir = Vector2.new(rel.X, -rel.Y)
                        dir = dir.Magnitude < 1e-3 and Vector2.new(0, 1) or dir.Unit
                        a.Position = UDim2.fromOffset(size.X / 2 + dir.X * (math.min(size.X, size.Y) / 2 - 40),
                                                      size.Y / 2 + dir.Y * (math.min(size.X, size.Y) / 2 - 40))
                        a.Rotation = math.deg(math.atan2(dir.X, -dir.Y))
                        a.Visible = true
                    end
                end
            end
        end)
    end,
})

module({
    Name = "Atmosphere", Category = "Render",
    Options = { { Name = "Density", Type = "Slider", Min = 0, Max = 100, Default = 35 } },
    Enable = function(self)
        local atm = self.Track(mk("Atmosphere", { Name = "PV4FX", Color = Color3.fromRGB(170, 190, 255) }, Lighting))
        self.Bind(RunService.Heartbeat, function() atm.Density = self.Values.Density / 100 end)
    end,
})

module({
    Name = "Breadcrumbs", Category = "Render", -- trail follows the current character; re-enable after respawn
    Enable = function(self)
        local r = myRoot()
        if not r then error("no character") end
        local a0 = self.Track(mk("Attachment", { Position = Vector3.new(0, -2.8, 0.5) }, r))
        local a1 = self.Track(mk("Attachment", { Position = Vector3.new(0, -2.8, -0.5) }, r))
        self.Track(mk("Trail", {
            Attachment0 = a0, Attachment1 = a1, Lifetime = 3,
            Color = ColorSequence.new(accent()), Transparency = NumberSequence.new(0.2, 1),
        }, r))
    end,
})

module({
    Name = "Chams", Category = "Render", -- Roblox allows about 31 Highlights at once
    Options = { { Name = "Fill", Type = "Slider", Min = 0, Max = 100, Default = 50 } },
    Enable = function(self)
        perPlayerFx(self, function(c)
            return mk("Highlight", { Name = "PV4Chams", Adornee = c, FillColor = accent(), FillTransparency = 0.5,
                OutlineTransparency = 1, DepthMode = Enum.HighlightDepthMode.AlwaysOnTop }, Hub.Root)
        end, function(_, _, o) o.FillTransparency = 1 - self.Values.Fill / 100 end, 0.5)
    end,
})

module({
    Name = "ESP", Category = "Render", -- objects live in the hub's own container, not inside characters
    Options = { { Name = "Box mode", Type = "Toggle", Default = false } },
    Enable = function(self)
        local boxMode = self.Values["Box mode"]
        perPlayerFx(self, function(c)
            if boxMode then
                local root = c:FindFirstChild("HumanoidRootPart")
                if not root then return nil end
                return mk("BoxHandleAdornment", { Name = "PV4ESP", Adornee = root, Size = Vector3.new(4, 6, 2),
                    Transparency = 0.6, Color3 = Color3.new(1, 1, 1), AlwaysOnTop = true, ZIndex = 1 }, Hub.Root)
            end
            return mk("Highlight", { Name = "PV4ESP", Adornee = c, FillTransparency = 1, OutlineColor = Color3.new(1, 1, 1),
                DepthMode = Enum.HighlightDepthMode.AlwaysOnTop }, Hub.Root)
        end, nil, 0.5)
    end,
})

-- name-matching ESP. The name hints are GUESSES, check them with Dex in your game.
local NAME_HINTS = { Bed = "bed", Storage = "chest", Crop = "crop" }
local function worldEsp(name, matcher, color)
    module({
        Name = name, Category = "Render",
        Enable = function(self)
            local objs, count, scanning = {}, 0, true
            local function consider(d)
                if objs[d] or count >= 25 then return end
                if (d:IsA("Model") or d:IsA("BasePart")) and matcher(d) then
                    if d:FindFirstAncestorOfClass("Model") and Players:GetPlayerFromCharacter(d:FindFirstAncestorOfClass("Model")) then return end
                    objs[d] = mk("Highlight", { Name = "PV4World", Adornee = d, FillColor = color, FillTransparency = 0.6,
                        OutlineColor = color, DepthMode = Enum.HighlightDepthMode.AlwaysOnTop }, Hub.Root)
                    count += 1
                end
            end
            task.spawn(function()
                local n = 0
                for _, d in ipairs(workspace:GetDescendants()) do
                    if not scanning then return end
                    consider(d)
                    n += 1
                    if n % 400 == 0 then task.wait() end
                end
            end)
            self.Bind(workspace.DescendantAdded, consider)
            self.Bind(workspace.DescendantRemoving, function(d)
                if objs[d] then objs[d]:Destroy() objs[d] = nil count -= 1 end
            end)
            table.insert(self.Jan, function()
                scanning = false
                for _, o in pairs(objs) do o:Destroy() end
                table.clear(objs)
            end)
        end,
    })
end
local function hint(h) return function(d) return d.Name:lower():find(h, 1, true) ~= nil end end
worldEsp("BedESP", hint(NAME_HINTS.Bed), Color3.fromRGB(255, 90, 90))
worldEsp("StorageESP", hint(NAME_HINTS.Storage), Color3.fromRGB(255, 200, 60))
worldEsp("CropESP", hint(NAME_HINTS.Crop), Color3.fromRGB(90, 220, 110))
worldEsp("ItemESP", function(d)
    return d:IsA("Tool") and not Players:GetPlayerFromCharacter(d.Parent)
end, Color3.fromRGB(120, 200, 255))

local function fpsBoost(name, category)
    module({
        Name = name, Category = category,
        Enable = function(self)
            self.shadows = Lighting.GlobalShadows
            Lighting.GlobalShadows = false
            pcall(function() settings().Rendering.QualityLevel = Enum.QualityLevel.Level01 end)
            self.off = {}
            for _, e in ipairs(Lighting:GetChildren()) do
                if e:IsA("PostEffect") and e.Enabled and e ~= Hub.Blur and not e.Name:find("PV4") then
                    e.Enabled = false
                    table.insert(self.off, e)
                end
            end
        end,
        Disable = function(self)
            if self.shadows ~= nil then Lighting.GlobalShadows = self.shadows end
            for _, e in ipairs(self.off or {}) do if e.Parent then e.Enabled = true end end
            pcall(function() settings().Rendering.QualityLevel = Enum.QualityLevel.Automatic end)
        end,
    })
end
fpsBoost("FPSBooster", "Render")
fpsBoost("FPSBoost", "Legit")

module({
    Name = "Health", Category = "Render", -- on-screen readout of your own health
    Enable = function(self)
        local lbl = self.Track(mk("TextLabel", {
            AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -90), Size = UDim2.fromOffset(160, 24),
            BackgroundTransparency = 1, TextColor3 = accent(), Font = Enum.Font.GothamBold, TextSize = 16,
        }, Hub.Fx))
        self.Bind(RunService.Heartbeat, function()
            local h = myHum()
            lbl.Text = h and ("HP %d / %d"):format(math.floor(h.Health), math.floor(h.MaxHealth)) or ""
        end)
    end,
})

module({
    Name = "NameTags", Category = "Render",
    Enable = function(self)
        perPlayerFx(self, function(c, p)
            local head = c:FindFirstChild("Head")
            if not head then return nil end
            local bb = mk("BillboardGui", { Name = "PV4Tag", Adornee = head, Size = UDim2.fromOffset(170, 30),
                StudsOffset = Vector3.new(0, 2.5, 0), AlwaysOnTop = true }, Hub.Root)
            mk("TextLabel", { Name = "T", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, TextColor3 = Color3.new(1, 1, 1),
                TextStrokeTransparency = 0.5, Font = Enum.Font.GothamBold, TextSize = 14, Text = p.DisplayName }, bb)
            return bb
        end, function(c, p, o)
            local h, t = c:FindFirstChildOfClass("Humanoid"), o:FindFirstChild("T")
            if h and t then t.Text = ("%s [%d]"):format(p.DisplayName, math.floor(h.Health)) end
        end, 0.25)
    end,
})

module({
    Name = "Shaders", Category = "Render",
    Options = {
        { Name = "Saturation", Type = "Slider", Min = -100, Max = 100, Default = 25 },
        { Name = "Contrast",   Type = "Slider", Min = -100, Max = 100, Default = 10 },
    },
    Enable = function(self)
        local cc = self.Track(mk("ColorCorrectionEffect", { Name = "PV4FX" }, Lighting))
        self.Track(mk("BloomEffect", { Name = "PV4FX", Intensity = 0.4, Size = 24, Threshold = 1 }, Lighting))
        self.Bind(RunService.Heartbeat, function()
            cc.Saturation, cc.Contrast = self.Values.Saturation / 100, self.Values.Contrast / 100
        end)
    end,
})

-- UTILITY ----------------------------------------------------------------
module({
    Name = "AntiRagdoll", Category = "Utility",
    Enable = function(self)
        self.Bind(RunService.Heartbeat, function()
            local h = myHum()
            if h then
                h:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
                h:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
            end
        end)
    end,
    Disable = function()
        local h = myHum()
        if h then
            h:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
            h:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, true)
        end
    end,
})

module({
    Name = "AutoRejoin", Category = "Utility",
    Enable = function(self)
        self.Bind(GuiService.ErrorMessageChanged, function(msg)
            if msg and msg ~= "" then TeleportService:Teleport(game.PlaceId, LP) end
        end)
    end,
})

module({
    Name = "AutoShoot", Category = "Utility", -- fires the equipped tool when a visible player is in range; aim with AimAssist
    Options = { { Name = "Range", Type = "Slider", Min = 10, Max = 150, Default = 60 } },
    Enable = function(self)
        local last = 0
        self.Bind(RunService.Heartbeat, function()
            local now = os.clock()
            if now - last < 0.2 then return end
            local t = nearest(self.Values.Range)
            local tool = myTool()
            if t and tool and canSee(t) then last = now tool:Activate() end
        end)
    end,
})

module({
    Name = "CheatDetector", Category = "Utility", -- heuristic: flags players moving faster than the threshold
    Options = { { Name = "Speed limit", Type = "Slider", Min = 40, Max = 200, Default = 70 } },
    Enable = function(self)
        local acc, flagged = 0, {}
        self.Bind(RunService.Heartbeat, function(dt)
            acc += dt
            if acc < 0.5 then return end
            acc = 0
            eachTarget(function(p, _, r)
                local v = r.AssemblyLinearVelocity
                local speed = Vector3.new(v.X, 0, v.Z).Magnitude
                if speed > self.Values["Speed limit"] and os.clock() - (flagged[p] or -60) > 30 then
                    flagged[p] = os.clock()
                    warn(("[PichusV4] CheatDetector: %s moving at %d studs/s"):format(p.Name, math.floor(speed)))
                    Hub.Notify("CheatDetector", ("%s is moving at %d studs/s"):format(p.DisplayName, math.floor(speed)), 4)
                end
            end)
        end)
    end,
})

module({
    Name = "Panic", Category = "Utility", -- unloads everything
    Enable = function() task.defer(function() Hub.Unload() end) end,
})

local function oneShot(name, action)
    module({
        Name = name, Category = "Utility",
        Enable = function()
            task.defer(function()
                local ok, err = pcall(action)
                if not ok then warn("[PichusV4] " .. name .. ": " .. tostring(err)) end
                Hub.Set(name, false)
            end)
        end,
    })
end

oneShot("Rejoin", function() TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LP) end)

oneShot("ServerHop", function() -- needs HttpGet to reach games.roblox.com on your executor
    local url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100"):format(game.PlaceId)
    local data = HttpService:JSONDecode(game:HttpGet(url)).data
    for _, s in ipairs(data) do
        if s.id ~= game.JobId and s.playing < s.maxPlayers then
            TeleportService:TeleportToPlaceInstance(game.PlaceId, s.id, LP)
            return
        end
    end
    error("no other server with free slots found")
end)

-- WORLD ------------------------------------------------------------------
module({
    Name = "Anti-AFK", Category = "World",
    Enable = function(self)
        local VU = game:GetService("VirtualUser")
        self.Bind(LP.Idled, function() VU:CaptureController() VU:ClickButton2(Vector2.new()) end)
    end,
})

module({
    Name = "FastProxPrompt", Category = "World", -- sets every ProximityPrompt hold time to 0
    Enable = function(self)
        self.saved = {}
        local function fix(d)
            if d:IsA("ProximityPrompt") then
                if self.saved and self.saved[d] == nil then self.saved[d] = d.HoldDuration end
                d.HoldDuration = 0
            end
        end
        task.spawn(function()
            local n = 0
            for _, d in ipairs(workspace:GetDescendants()) do
                if not self.saved then return end
                fix(d)
                n += 1
                if n % 500 == 0 then task.wait() end
            end
        end)
        self.Bind(workspace.DescendantAdded, fix)
    end,
    Disable = function(self)
        for d, v in pairs(self.saved or {}) do if d.Parent then d.HoldDuration = v end end
        self.saved = nil
    end,
})

module({
    Name = "Freecam", Category = "World", -- WASD + E/Q, mouse look
    Options = { { Name = "Speed", Type = "Slider", Min = 10, Max = 200, Default = 50 } },
    Enable = function(self)
        local cam = workspace.CurrentCamera
        local pitch, yaw = cam.CFrame:ToOrientation()
        self.cf = cam.CFrame
        local h = myHum()
        self.ws = h and h.WalkSpeed
        if h then h.WalkSpeed = 0 end
        cam.CameraType = Enum.CameraType.Scriptable
        UIS.MouseBehavior = Enum.MouseBehavior.LockCenter
        self.Bind(UIS.InputChanged, function(i)
            if i.UserInputType == Enum.UserInputType.MouseMovement then
                yaw -= math.rad(i.Delta.X * 0.3)
                pitch = math.clamp(pitch - math.rad(i.Delta.Y * 0.3), -1.5, 1.5)
            end
        end)
        self.Bind(RunService.RenderStepped, function(dt)
            local mv = Vector3.zero
            if UIS:IsKeyDown(Enum.KeyCode.W) then mv += Vector3.new(0, 0, -1) end
            if UIS:IsKeyDown(Enum.KeyCode.S) then mv += Vector3.new(0, 0, 1) end
            if UIS:IsKeyDown(Enum.KeyCode.A) then mv += Vector3.new(-1, 0, 0) end
            if UIS:IsKeyDown(Enum.KeyCode.D) then mv += Vector3.new(1, 0, 0) end
            if UIS:IsKeyDown(Enum.KeyCode.E) then mv += Vector3.new(0, 1, 0) end
            if UIS:IsKeyDown(Enum.KeyCode.Q) then mv += Vector3.new(0, -1, 0) end
            local cf = CFrame.new(self.cf.Position) * CFrame.fromOrientation(pitch, yaw, 0)
            cf = cf * CFrame.new(mv * self.Values.Speed * dt)
            self.cf = cf
            workspace.CurrentCamera.CFrame = cf
        end)
    end,
    Disable = function(self)
        local cam = workspace.CurrentCamera
        if cam then cam.CameraType = Enum.CameraType.Custom end
        UIS.MouseBehavior = Enum.MouseBehavior.Default
        local h = myHum()
        if h and self.ws then h.WalkSpeed = self.ws end
    end,
})

module({
    Name = "Gravity", Category = "World",
    Options = { { Name = "Gravity", Type = "Slider", Min = 0, Max = 196, Default = 100 } },
    Enable = function(self)
        self.orig = workspace.Gravity
        self.Bind(RunService.Heartbeat, function() workspace.Gravity = self.Values.Gravity end)
    end,
    Disable = function(self) if self.orig then workspace.Gravity = self.orig end end,
})

module({
    Name = "Parkour", Category = "World", -- jumps at ledges
    Enable = function(self)
        self.Bind(RunService.Heartbeat, function()
            local r, h = myRoot(), myHum()
            if not r or not h or h.MoveDirection.Magnitude < 0.1 or h.FloorMaterial == Enum.Material.Air then return end
            if not workspace:Raycast(r.Position + h.MoveDirection.Unit * 2.2, Vector3.new(0, -6, 0), rayParams()) then
                h.Jump = true
            end
        end)
    end,
})

module({
    Name = "SafeWalk", Category = "World",
    Enable = function(self)
        self.Bind(RunService.Heartbeat, function()
            local r, h = myRoot(), myHum()
            if not r or not h or h.MoveDirection.Magnitude < 0.1 or h.FloorMaterial == Enum.Material.Air then return end
            if not workspace:Raycast(r.Position + h.MoveDirection.Unit * 2, Vector3.new(0, -7, 0), rayParams()) then
                local v = r.AssemblyLinearVelocity
                r.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
            end
        end)
    end,
})

module({
    Name = "Xray", Category = "World",
    Enable = function(self)
        self.parts = {}
        task.spawn(function()
            local n = 0
            for _, d in ipairs(workspace:GetDescendants()) do
                if not self.parts then return end
                if d:IsA("BasePart") then
                    local m = d:FindFirstAncestorOfClass("Model")
                    if not (m and m:FindFirstChildOfClass("Humanoid")) then
                        self.parts[d] = d.LocalTransparencyModifier
                        d.LocalTransparencyModifier = 0.7
                    end
                end
                n += 1
                if n % 500 == 0 then task.wait() end
            end
        end)
    end,
    Disable = function(self)
        for p, v in pairs(self.parts or {}) do if p.Parent then p.LocalTransparencyModifier = v end end
        self.parts = nil
    end,
})

-- LEGIT ------------------------------------------------------------------
module({
    Name = "FOV", Category = "Legit",
    Options = { { Name = "FOV", Type = "Slider", Min = 30, Max = 120, Default = 90 } },
    Enable = function(self)
        self.Bind(RunService.RenderStepped, function()
            local cam = workspace.CurrentCamera
            if cam then cam.FieldOfView = self.Values.FOV end
        end)
    end,
    Disable = function()
        local cam = workspace.CurrentCamera
        if cam then cam.FieldOfView = 70 end
    end,
})

-- UNAVAILABLE: shown dimmed, they print their reason when clicked ----------
local R_GAME  = "game-specific, needs this game's own remote or data (send me the remote name and arguments)"
local R_ASSET = "needs an asset id I don't have"
local R_NET   = "needs a network or anti-cheat hook I can't confirm on your executor"
local R_INPUT = "needs a text-input option, not built yet"
local NA = {
    Combat    = { { "HitregAdjuster", R_GAME }, { "SilentAim", R_GAME }, { "SilentAura", R_GAME } },
    Blatant   = { { "AntiHit", R_GAME }, { "AntiVoidFlag", R_NET }, { "CannonSpeed", R_GAME }, { "FastBreak", R_GAME },
                  { "KeepSprint", R_GAME }, { "Invisible", R_NET }, { "Timer", "Roblox has no client tick-rate control" } },
    Render    = { { "BedPlates", R_GAME }, { "HeadBlockESP", R_GAME }, { "KitDisplay", R_GAME }, { "KitESP", R_GAME },
                  { "KitSkinChanger", R_ASSET }, { "SkinChanger", R_ASSET }, { "Cape", R_ASSET }, { "ChinaHat", R_ASSET },
                  { "GamingChair", R_ASSET }, { "PlayerModel", R_ASSET }, { "SetEmote", R_ASSET }, { "Search", R_INPUT } },
    Utility   = { { "AntiSuffocate", R_GAME }, { "AutoMatchDodge", R_GAME }, { "AutoPearl", R_GAME }, { "AutoPearlAggro", R_GAME },
                  { "AutoQueue", R_GAME }, { "AutoVoidDrop", R_GAME }, { "Clutch", R_GAME }, { "DeviceSpoofer", R_NET },
                  { "FakeLag", R_NET }, { "InfiniteKrystal", R_GAME }, { "KitExtender", R_GAME }, { "MatchHistoryViewer", R_GAME },
                  { "AnimationPlayer", R_INPUT }, { "Blink", R_NET }, { "ChatSpammer", R_INPUT }, { "Disabler", R_NET },
                  { "StaffDetector", R_GAME } },
    World     = { { "AutoTool", R_GAME }, { "BedAssist", R_GAME }, { "BedProtector", R_GAME }, { "Block-In", R_GAME },
                  { "ChestSteal", R_GAME }, { "CrosshairPlace", R_GAME }, { "FastPlace", R_GAME }, { "KitSpy", R_GAME },
                  { "Nuker", R_GAME }, { "PhaseMine", R_GAME }, { "PhasePlace", R_GAME } },
    Inventory = { { "ArmorSwitch", R_GAME }, { "AutoBank", R_GAME }, { "AutoBuy", R_GAME }, { "AutoChestSplit", R_GAME },
                  { "AutoConsume", R_GAME }, { "AutoFish", R_GAME }, { "AutoHotbar", R_GAME }, { "AutoSteal", R_GAME },
                  { "FastConsume", R_GAME }, { "NearBank", R_GAME } },
    -- only the kits visible in the video; the list there scrolls further than the video showed
    Kits      = { { "AutoAbaddon", R_GAME }, { "AutoAdetunde", R_GAME }, { "AutoAgni", R_GAME }, { "AutoArachne", R_GAME },
                  { "AutoBeekeeper", R_GAME }, { "AutoBountyHunter", R_GAME }, { "AutoBuilder", R_GAME }, { "AutoCaitlyn", R_GAME },
                  { "AutoCard", R_GAME }, { "AutoCobalt", R_GAME }, { "AutoCogsworth", R_GAME }, { "AutoConqueror", R_GAME } },
    Legit     = { { "Disguise", R_ASSET }, { "SongBeats", R_ASSET } },
}
for cat, list in pairs(NA) do
    for _, e in ipairs(list) do na(e[1], cat, e[2]) end
end

-- UI ---------------------------------------------------------------------
local Categories = { "Combat", "Blatant", "Render", "Utility", "World", "Inventory", "Minigames", "Legit", "Kits" }

local function isPointer(i)
    return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch
end

local function ubind(signal, fn) local c = signal:Connect(fn) table.insert(ui.conns, c) return c end

local function destroyUI()
    for _, c in ipairs(ui.conns) do pcall(c.Disconnect, c) end
    table.clear(ui.conns)
    if Hub.Gui then Hub.Gui:Destroy() Hub.Gui = nil end
    if Hub.Blur then Hub.Blur:Destroy() Hub.Blur = nil end
    table.clear(ui.rows)
    ui.drag, ui.slider, ui.menu, ui.refresh = nil, nil, nil, nil
end

function Hub.SetMenu(v)
    ui.menuVisible = v
    if ui.menu then ui.menu.Visible = v end
    if Hub.Blur then
        Hub.Blur.Size = GuiS.Values["Blur intensity"]
        Hub.Blur.Enabled = v and GuiS.Values["Blur background"]
    end
end

local buildUI
function Hub.Rebuild()
    task.defer(function()
        destroyUI()
        local ok, err = xpcall(buildUI, debug.traceback)
        if not ok then warn("[PichusV4] UI rebuild failed:\n" .. tostring(err)) end
    end)
end

-- keybinds and Right Shift live on the hub so they survive a UI rebuild
bind(UIS.InputBegan, function(i, gp)
    if i.UserInputType ~= Enum.UserInputType.Keyboard then return end
    if UIS:GetFocusedTextBox() then return end
    if ui.binding then
        local n = ui.binding
        ui.binding = nil
        if i.KeyCode == Enum.KeyCode.Backspace or i.KeyCode == Enum.KeyCode.Delete then
            Hub.Binds[n] = nil
        elseif i.KeyCode ~= Enum.KeyCode.Escape then
            Hub.Binds[n] = i.KeyCode
        end
        saveSettings()
        if ui.refresh then ui.refresh() end
        return
    end
    if i.KeyCode == Enum.KeyCode.RightShift then Hub.SetMenu(not ui.menuVisible) return end
    if gp then return end
    for name, key in pairs(Hub.Binds) do
        local m = Hub.Modules[name]
        if key == i.KeyCode and m then Hub.Set(name, not m.on) end
    end
end)

function buildUI()
    local ACC = accent()
    local sg = mk("ScreenGui", { Name = "PichusV4", ResetOnSpawn = false, DisplayOrder = 999, IgnoreGuiInset = true })
    if not attach(sg) then sg:Destroy() error("no parent accepted the GUI") end
    Hub.Gui = sg

    local menu = mk("Frame", { Name = "Menu", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = ui.menuVisible }, sg)
    ui.menu = menu
    Hub.Blur = mk("BlurEffect", { Name = "PV4Blur", Size = GuiS.Values["Blur intensity"], Enabled = false }, Lighting)

    ubind(UIS.InputChanged, function(i)
        if i.UserInputType ~= Enum.UserInputType.MouseMovement and i.UserInputType ~= Enum.UserInputType.Touch then return end
        if ui.slider then ui.slider(i.Position.X) end
        local d = ui.drag
        if d then
            local delta = i.Position - d.start
            d.frame.Position = UDim2.new(d.pos.X.Scale, d.pos.X.Offset + delta.X, d.pos.Y.Scale, d.pos.Y.Offset + delta.Y)
        end
    end)
    ubind(UIS.InputEnded, function(i) if isPointer(i) then ui.drag, ui.slider = nil, nil end end)

    local function makeDraggable(handle, frame)
        handle.InputBegan:Connect(function(i)
            if isPointer(i) then ui.drag = { frame = frame, start = i.Position, pos = frame.Position } end
        end)
    end

    local function panel(title, x, y, w, parent)
        local f = mk("Frame", { Size = UDim2.fromOffset(w, 0), AutomaticSize = Enum.AutomaticSize.Y,
            Position = UDim2.fromOffset(x, y), BackgroundColor3 = BG, BorderSizePixel = 0 }, parent or menu)
        mk("UICorner", { CornerRadius = UDim.new(0, 5) }, f)
        mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, f)
        local head = mk("TextLabel", { Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1, Text = "  " .. title,
            TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.GothamMedium, TextSize = 13,
            TextColor3 = Color3.new(1, 1, 1), LayoutOrder = 0 }, f)
        makeDraggable(head, f)
        return f
    end

    -- option widgets (Slider, Toggle, Cycle) shared by modules and settings panels
    local function changed(def, name)
        if def.OnChange then pcall(def.OnChange, name) end
    end

    local function sliderWidget(parent, def, opt)
        local f = mk("Frame", { Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1 }, parent)
        local lbl = mk("TextLabel", { Position = UDim2.fromOffset(8, 2), Size = UDim2.new(1, -16, 0, 14), BackgroundTransparency = 1,
            TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = TXT }, f)
        local track = mk("Frame", { Position = UDim2.new(0, 8, 0, 22), Size = UDim2.new(1, -16, 0, 5),
            BackgroundColor3 = Color3.fromRGB(60, 60, 60), BorderSizePixel = 0 }, f)
        local fill = mk("Frame", { BackgroundColor3 = ACC, BorderSizePixel = 0 }, track)
        local function show()
            local a = (def.Values[opt.Name] - opt.Min) / (opt.Max - opt.Min)
            fill.Size = UDim2.new(math.clamp(a, 0, 1), 0, 1, 0)
            lbl.Text = ("%s: %d"):format(opt.Name, def.Values[opt.Name])
        end
        def.Show[opt.Name] = show
        show()
        local function fromX(x)
            local a = math.clamp((x - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
            def.Values[opt.Name] = math.floor(opt.Min + a * (opt.Max - opt.Min) + 0.5)
            show()
            changed(def, opt.Name)
        end
        track.InputBegan:Connect(function(i)
            if isPointer(i) then ui.slider = fromX fromX(i.Position.X) end
        end)
    end

    local function toggleWidget(parent, def, opt)
        local f = mk("Frame", { Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1 }, parent)
        mk("TextLabel", { Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -60, 1, 0), BackgroundTransparency = 1,
            TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = TXT, Text = opt.Name }, f)
        local sw = mk("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(32, 16),
            Text = "", AutoButtonColor = false, BorderSizePixel = 0 }, f)
        mk("UICorner", { CornerRadius = UDim.new(1, 0) }, sw)
        local knob = mk("Frame", { Size = UDim2.fromOffset(12, 12), BorderSizePixel = 0, BackgroundColor3 = Color3.new(1, 1, 1) }, sw)
        mk("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)
        local function show()
            local on = def.Values[opt.Name] == true
            sw.BackgroundColor3 = on and ACC or Color3.fromRGB(70, 70, 70)
            knob.Position = UDim2.fromOffset(on and 18 or 2, 2)
        end
        def.Show[opt.Name] = show
        show()
        sw.MouseButton1Click:Connect(function()
            def.Values[opt.Name] = not def.Values[opt.Name]
            show()
            changed(def, opt.Name)
        end)
    end

    local function cycleWidget(parent, def, opt)
        local b = mk("TextButton", { Size = UDim2.new(1, -16, 0, 26), BackgroundColor3 = ROW, BorderSizePixel = 0, AutoButtonColor = false,
            TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = TXT }, parent)
        mk("UICorner", { CornerRadius = UDim.new(0, 4) }, b)
        local function show() b.Text = ("  %s - %s"):format(opt.Name, tostring(def.Values[opt.Name])) end
        def.Show[opt.Name] = show
        show()
        b.MouseButton1Click:Connect(function()
            local idx = table.find(opt.List, def.Values[opt.Name]) or 0
            def.Values[opt.Name] = opt.List[idx % #opt.List + 1]
            show()
            changed(def, opt.Name)
        end)
        return b
    end

    local function widget(parent, def, opt)
        if opt.Type == "Toggle" then toggleWidget(parent, def, opt)
        elseif opt.Type == "Cycle" then
            local holder = mk("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1 }, parent)
            local b = cycleWidget(holder, def, opt)
            b.Position = UDim2.fromOffset(8, 3)
        else sliderWidget(parent, def, opt) end
    end

    -- module rows ----------------------------------------------------------
    local function styleRow(name)
        local r, m = ui.rows[name], Hub.Modules[name]
        if not r or not m then return end
        local on = m.on
        r.btn.BackgroundColor3 = on and ACC or ROW
        r.btn.TextColor3 = on and Color3.fromRGB(20, 20, 20) or (m.impl.Unavailable and DIM or TXT)
        r.btn.Text = (Hub.Favs[name] and "★ " or "  ") .. name
        local k = Hub.Binds[name]
        r.key.Text = ui.binding == name and "..." or (k and k.Name or "")
        r.key.TextColor3 = on and Color3.fromRGB(20, 20, 20) or DIM
    end

    local function addRow(parent, name, def)
        local wrap = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 1 }, parent)
        mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, wrap)
        local btn = mk("TextButton", { Size = UDim2.new(1, 0, 0, 28), BackgroundColor3 = ROW, BorderSizePixel = 0, AutoButtonColor = false,
            Text = "  " .. name, TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.Gotham, TextSize = 12,
            TextColor3 = TXT, LayoutOrder = 0 }, wrap)
        local key = mk("TextLabel", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, def.Options and -28 or -8, 0, 0),
            Size = UDim2.fromOffset(60, 28), BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Right,
            Font = Enum.Font.Gotham, TextSize = 10, Text = "" }, btn)
        ui.rows[name] = { btn = btn, key = key }
        btn.MouseButton1Click:Connect(function()
            if UIS:IsKeyDown(Enum.KeyCode.LeftShift) then
                Hub.Favs[name] = not Hub.Favs[name] or nil
                saveSettings()
                if ui.refresh then ui.refresh() end
            elseif UIS:IsKeyDown(Enum.KeyCode.LeftControl) then
                ui.binding = name
                styleRow(name)
            else
                Hub.Set(name, not Hub.Modules[name].on)
            end
        end)
        btn.InputBegan:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.MouseButton3 then ui.binding = name styleRow(name) end
        end)
        if def.Options then
            local box = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
                BackgroundColor3 = Color3.fromRGB(40, 40, 40), BorderSizePixel = 0, Visible = false, LayoutOrder = 1 }, wrap)
            mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, box)
            for _, opt in ipairs(def.Options) do widget(box, def, opt) end
            local dots = mk("TextButton", { Size = UDim2.fromOffset(24, 28), Position = UDim2.new(1, -26, 0, 0), BackgroundTransparency = 1,
                Text = "⋮", Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = TXT, ZIndex = 2 }, btn)
            dots.MouseButton1Click:Connect(function() box.Visible = not box.Visible end)
            btn.MouseButton2Click:Connect(function() box.Visible = not box.Visible end)
        end
        styleRow(name)
    end

    -- category panels ------------------------------------------------------
    local panels, x = {}, 180
    for _, cat in ipairs(Categories) do
        panels[cat] = panel(cat, x, 50, 160)
        x += 170
    end
    local byCat = {}
    for name, m in pairs(Hub.Modules) do
        local c = m.impl.Category
        byCat[c] = byCat[c] or {}
        table.insert(byCat[c], name)
    end
    for cat, names in pairs(byCat) do
        table.sort(names, function(a, b) return a:lower() < b:lower() end)
        if panels[cat] then
            for _, name in ipairs(names) do addRow(panels[cat], name, Hub.Modules[name].impl) end
        end
    end
    for cat, p in pairs(panels) do p.Visible = byCat[cat] ~= nil end

    -- settings panels (hidden until opened from the sidebar) ---------------
    local function settingsPanel(title, def, px, py)
        local p = panel(title, px, py, 200)
        for _, opt in ipairs(def.Options) do widget(p, def, opt) end
        p.Visible = false
        return p
    end

    GuiS.OnChange = function(name)
        saveSettings()
        if name == "Theme" then Hub.Rebuild() else Hub.SetMenu(ui.menuVisible) end
    end
    local guiPanel = settingsPanel("GUI", GuiS, 200, 90)
    do
        local reset = mk("TextButton", { Size = UDim2.new(1, -16, 0, 26), BackgroundColor3 = ROW, BorderSizePixel = 0, AutoButtonColor = false,
            Text = "  Reset GUI positions", TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = TXT }, guiPanel)
        mk("UICorner", { CornerRadius = UDim.new(0, 4) }, reset)
        reset.MouseButton1Click:Connect(function() Hub.Rebuild() end)
    end

    local list -- arraylist (assigned below)
    local refreshList
    TextS.OnChange = function() saveSettings() if refreshList then refreshList() end end
    local textPanel = settingsPanel("Text GUI", TextS, 220, 110)

    local targetFrame, bindsFrame
    OverS.OnChange = function()
        saveSettings()
        if list then list.Visible = OverS.Values["Text GUI"] end
        if targetFrame then targetFrame.Visible = OverS.Values["Target Info"] end
        if bindsFrame then bindsFrame.Visible = OverS.Values["Keybinds"] end
    end
    local overPanel = settingsPanel("Overlays", OverS, 240, 130)
    do
        local spot = mk("TextButton", { Size = UDim2.new(1, 0, 0, 28), BackgroundColor3 = ROW, BorderSizePixel = 0, AutoButtonColor = false,
            Text = "  Spotify", TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = DIM }, overPanel)
        spot.MouseButton1Click:Connect(function()
            warn("[PichusV4] Spotify unavailable: needs Spotify's web API login, not something a Roblox client script can do")
            Hub.Notify("Spotify", "unavailable: needs Spotify's web API login", 4)
        end)
    end

    -- sidebar --------------------------------------------------------------
    local side = panel("Pichus V4", 10, 50, 160)
    for idx, cat in ipairs(Categories) do
        local b = mk("TextButton", { Size = UDim2.new(1, 0, 0, 28), BackgroundColor3 = ROW, BorderSizePixel = 0, AutoButtonColor = false,
            Text = "  " .. cat, TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = TXT,
            LayoutOrder = idx }, side)
        b.MouseButton1Click:Connect(function() panels[cat].Visible = not panels[cat].Visible end)
    end
    mk("TextLabel", { Size = UDim2.new(1, 0, 0, 20), BackgroundTransparency = 1, Text = "  MISC", TextXAlignment = Enum.TextXAlignment.Left,
        Font = Enum.Font.Gotham, TextSize = 10, TextColor3 = DIM, LayoutOrder = 50 }, side)
    for idx, e in ipairs({ { "Overlays", overPanel }, { "GUI settings", guiPanel }, { "Text GUI settings", textPanel } }) do
        local b = mk("TextButton", { Size = UDim2.new(1, 0, 0, 28), BackgroundColor3 = ROW, BorderSizePixel = 0, AutoButtonColor = false,
            Text = "  " .. e[1], TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = TXT,
            LayoutOrder = 50 + idx }, side)
        b.MouseButton1Click:Connect(function() e[2].Visible = not e[2].Visible end)
    end

    -- favorites (Shift+Click a module to star it) --------------------------
    local favPanel = panel("Favorites", 10, 470, 160)
    local function renderFavs()
        for _, c in ipairs(favPanel:GetChildren()) do if c.Name == "FRow" then c:Destroy() end end
        local names = {}
        for n in pairs(Hub.Favs) do if Hub.Modules[n] then table.insert(names, n) end end
        table.sort(names, function(a, b) return a:lower() < b:lower() end)
        for idx, n in ipairs(names) do
            local m = Hub.Modules[n]
            local b = mk("TextButton", { Name = "FRow", Size = UDim2.new(1, 0, 0, 26), BorderSizePixel = 0, AutoButtonColor = false,
                BackgroundColor3 = m.on and ACC or ROW, Text = "  " .. n, TextXAlignment = Enum.TextXAlignment.Left,
                Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = m.on and Color3.fromRGB(20, 20, 20) or TXT, LayoutOrder = idx }, favPanel)
            b.MouseButton1Click:Connect(function() Hub.Set(n, not Hub.Modules[n].on) end)
        end
    end

    -- profiles -------------------------------------------------------------
    local Profiles = { default = { mods = {}, vals = {}, closet = false }, Closet = { mods = {}, vals = {}, closet = true } }
    local pfile = "PichusV4_profiles.json"
    if isfile and readfile and isfile(pfile) then
        pcall(function()
            for k, v in pairs(HttpService:JSONDecode(readfile(pfile))) do Profiles[k] = v end
        end)
    end
    local function saveProfiles()
        if writefile then pcall(writefile, pfile, HttpService:JSONEncode(Profiles)) end
    end
    local selected = Options.Closet == true and "Closet" or "default"
    local renderProfiles

    local function applyProfile(name)
        local pf = Profiles[name]
        if not pf then return end
        for n, vals in pairs(pf.vals or {}) do
            local m = Hub.Modules[n]
            if m then
                for k, v in pairs(vals) do
                    if m.impl.Values[k] ~= nil then m.impl.Values[k] = v end
                    if m.impl.Show[k] then m.impl.Show[k]() end
                end
            end
        end
        for n, m in pairs(Hub.Modules) do if m.on and not (pf.mods or {})[n] then Hub.Set(n, false) end end
        for n in pairs(pf.mods or {}) do if Hub.Modules[n] then Hub.Set(n, true) end end
        Config.Closet = pf.closet == true or Options.Closet == true
        selected = name
        renderProfiles()
    end

    local pp = panel("Profiles", 180, 520, 160)
    local nameBox = mk("TextBox", { Size = UDim2.new(1, -30, 0, 26), BackgroundColor3 = ROW, BorderSizePixel = 0, PlaceholderText = "Type name",
        Text = "", ClearTextOnFocus = false, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = TXT, PlaceholderColor3 = DIM, LayoutOrder = 1 }, pp)
    local plus = mk("TextButton", { Size = UDim2.fromOffset(26, 26), Position = UDim2.new(1, -28, 0, 32), BackgroundTransparency = 1, Text = "+",
        Font = Enum.Font.GothamBold, TextSize = 18, TextColor3 = ACC, ZIndex = 2 }, pp)
    plus.MouseButton1Click:Connect(function()
        local n = nameBox.Text:gsub("^%s+", ""):gsub("%s+$", "")
        if n == "" then return end
        local pf = { mods = {}, vals = {}, closet = Config.Closet }
        for name, m in pairs(Hub.Modules) do
            if m.on then pf.mods[name] = true end
            if m.impl.Options then pf.vals[name] = table.clone(m.impl.Values) end
        end
        Profiles[n], selected, nameBox.Text = pf, n, ""
        saveProfiles()
        renderProfiles()
    end)
    function renderProfiles()
        for _, c in ipairs(pp:GetChildren()) do if c.Name == "PRow" then c:Destroy() end end
        local names = {}
        for n in pairs(Profiles) do table.insert(names, n) end
        table.sort(names, function(a, b) return a:lower() < b:lower() end)
        for idx, n in ipairs(names) do
            local b = mk("TextButton", { Name = "PRow", Size = UDim2.new(1, 0, 0, 26), AutoButtonColor = false, BorderSizePixel = 0,
                BackgroundColor3 = n == selected and ACC or ROW, Text = "  " .. n, TextXAlignment = Enum.TextXAlignment.Left,
                Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = n == selected and Color3.fromRGB(20, 20, 20) or TXT,
                LayoutOrder = 10 + idx }, pp)
            b.MouseButton1Click:Connect(function() applyProfile(n) end)
        end
    end
    renderProfiles()

    -- search ---------------------------------------------------------------
    local search = mk("TextBox", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 10), Size = UDim2.fromOffset(240, 28),
        BackgroundColor3 = BG, BorderSizePixel = 0, PlaceholderText = "Search", Text = "", ClearTextOnFocus = false,
        Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = TXT, PlaceholderColor3 = DIM }, menu)
    mk("UICorner", { CornerRadius = UDim.new(0, 5) }, search)
    search:GetPropertyChangedSignal("Text"):Connect(function()
        local q = search.Text:lower()
        for name, r in pairs(ui.rows) do
            r.btn.TextTransparency = (q == "" or name:lower():find(q, 1, true)) and 0 or 0.75
        end
    end)

    -- HUD overlays (stay visible when the menu is hidden) -------------------
    list = mk("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 12), Size = UDim2.fromOffset(240, 0),
        AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = OverS.Values["Text GUI"] }, sg)
    mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Right }, list)
    local mark = mk("TextLabel", { Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1, Text = "PICHUS V4", TextXAlignment = Enum.TextXAlignment.Right,
        Font = Enum.Font.GothamBlack, TextSize = 18, TextColor3 = Color3.new(1, 1, 1), LayoutOrder = -1000 }, list)

    function refreshList()
        local V = TextS.Values
        mark.Visible = V.Watermark
        for _, c in ipairs(list:GetChildren()) do if c.Name == "Item" then c:Destroy() end end
        local names = {}
        for name, m in pairs(Hub.Modules) do
            if m.on and not (V["Hide render"] and m.impl.Category == "Render") then table.insert(names, name) end
        end
        if V.Sort == "Alphabet" then
            table.sort(names, function(a, b) return a:lower() < b:lower() end)
        else
            table.sort(names, function(a, b) if #a ~= #b then return #a > #b end return a < b end)
        end
        for idx, name in ipairs(names) do
            mk("TextLabel", { Name = "Item", Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1, Text = name,
                TextXAlignment = Enum.TextXAlignment.Right, Font = Enum.Font.Gotham, TextSize = 14, TextColor3 = ACC,
                TextStrokeTransparency = V.Shadow and 0.6 or 1, LayoutOrder = idx }, list)
        end
    end

    targetFrame = mk("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 150, 1, -140), Size = UDim2.fromOffset(200, 54),
        BackgroundColor3 = BG, BackgroundTransparency = 0.15, BorderSizePixel = 0, Visible = OverS.Values["Target Info"] }, sg)
    mk("UICorner", { CornerRadius = UDim.new(0, 5) }, targetFrame)
    local tName = mk("TextLabel", { Position = UDim2.fromOffset(10, 6), Size = UDim2.new(1, -20, 0, 20), BackgroundTransparency = 1, Text = "Target name",
        TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = Color3.new(1, 1, 1) }, targetFrame)
    local tTrack = mk("Frame", { Position = UDim2.fromOffset(10, 34), Size = UDim2.new(1, -20, 0, 8), BackgroundColor3 = Color3.fromRGB(50, 50, 50), BorderSizePixel = 0 }, targetFrame)
    mk("UICorner", { CornerRadius = UDim.new(1, 0) }, tTrack)
    local tFill = mk("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.fromRGB(30, 190, 90), BorderSizePixel = 0 }, tTrack)
    mk("UICorner", { CornerRadius = UDim.new(1, 0) }, tFill)
    local acc = 0
    ubind(RunService.Heartbeat, function(dt)
        acc += dt
        if acc < 0.1 or not targetFrame.Visible then return end
        acc = 0
        local t = nearest(100)
        local pl = t and Players:GetPlayerFromCharacter(t.Parent)
        local h = t and t.Parent:FindFirstChildOfClass("Humanoid")
        if pl and h then
            tName.Text = pl.DisplayName
            tFill.Size = UDim2.fromScale(math.clamp(h.Health / math.max(h.MaxHealth, 1), 0, 1), 1)
        else
            tName.Text, tFill.Size = "No target", UDim2.fromScale(0, 1)
        end
    end)

    bindsFrame = panel("Keybinds", 12, 300, 170, sg)
    bindsFrame.Visible = OverS.Values["Keybinds"]
    local function renderBinds()
        for _, c in ipairs(bindsFrame:GetChildren()) do if c.Name == "BRow" then c:Destroy() end end
        local names = {}
        for n in pairs(Hub.Binds) do table.insert(names, n) end
        table.sort(names, function(a, b) return a:lower() < b:lower() end)
        for idx, n in ipairs(names) do
            mk("TextLabel", { Name = "BRow", Size = UDim2.new(1, 0, 0, 22), BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
                Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = TXT, Text = ("  %s  [%s]"):format(n, Hub.Binds[n].Name), LayoutOrder = idx }, bindsFrame)
        end
    end

    function ui.refresh()
        for name in pairs(ui.rows) do styleRow(name) end
        renderFavs()
        renderBinds()
        refreshList()
    end

    Hub.OnState = function(name)
        styleRow(name)
        renderFavs()
        refreshList()
    end

    ui.refresh()
    Hub.SetMenu(ui.menuVisible)
end

local ok, err = xpcall(buildUI, debug.traceback)
if not ok then
    warn("[PichusV4] UI build failed:\n" .. tostring(err))
else
    print("[PichusV4] loaded, gui built, RightShift toggles the menu")
    Hub.Notify("Pichus V4", "loaded - RightShift toggles the menu", 3)
end
return Hub
