-- main.lua
local Options = ...
Options = type(Options) == "table" and Options or {}

local env = (getgenv and getgenv()) or _G
if env.__MyHub then
    pcall(env.__MyHub.Unload)
end

local Config = {
    Closet  = Options.Closet  == true,
    Premium = Options.Premium == true,
}

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local StarterGui       = game:GetService("StarterGui")

local Hub = { Modules = {}, Connections = {}, Config = Config }

function Hub.Notify(title, text, duration)
    if Config.Closet then return end
    pcall(function()
        StarterGui:SetCore("SendNotification", {
            Title = tostring(title),
            Text = tostring(text),
            Duration = duration or 4,
        })
    end)
end

function Hub.Register(name, module)
    assert(type(module.Enable) == "function" and type(module.Disable) == "function", name .. ": needs Enable/Disable")
    Hub.Modules[name] = { impl = module, on = false }
end

function Hub.Set(name, state)
    local m = Hub.Modules[name]
    if not m or m.on == state then return end
    local ok, err = pcall(state and m.impl.Enable or m.impl.Disable, Hub)
    if ok then
        m.on = state
        Hub.Notify(name, state and "enabled" or "disabled", 2)
    else
        warn("[PichusV4] " .. name .. " failed: " .. tostring(err))
        Hub.Notify(name, "error: " .. tostring(err), 5)
    end
end

function Hub.Unload()
    for _, m in pairs(Hub.Modules) do
        if m.on then pcall(m.impl.Disable, Hub) end
    end
    for _, c in ipairs(Hub.Connections) do pcall(c.Disconnect, c) end
    table.clear(Hub.Connections)
    table.clear(Hub.Modules)
    env.__MyHub = nil
end

env.__MyHub = Hub

-- Killaura ---------------------------------------------------------------
local KILLAURA_MAX_RANGE = 22 -- studs, hard cap
local KILLAURA_MIN_RANGE = 1

local Killaura = { Range = 15, Interval = 0.1 }

local function setRange(value)
    Killaura.Range = math.clamp(math.floor(value + 0.5), KILLAURA_MIN_RANGE, KILLAURA_MAX_RANGE)
end

-- Game-specific. Replace the body if your game attacks through a remote.
function Killaura.Attack(targetCharacter)
    local char = Players.LocalPlayer.Character
    local tool = char and char:FindFirstChildOfClass("Tool")
    if tool then tool:Activate() end
end

local auraConn, lastSwing = nil, 0

Hub.Register("Killaura", {
    Enable = function()
        if auraConn then return end
        auraConn = RunService.Heartbeat:Connect(function()
            local now = os.clock()
            if now - lastSwing < Killaura.Interval then return end
            local char = Players.LocalPlayer.Character
            local root = char and char:FindFirstChild("HumanoidRootPart")
            local hum  = char and char:FindFirstChildOfClass("Humanoid")
            if not root or not hum or hum.Health <= 0 then return end

            for _, player in ipairs(Players:GetPlayers()) do
                if player ~= Players.LocalPlayer and player.Character then
                    local tRoot = player.Character:FindFirstChild("HumanoidRootPart")
                    local tHum  = player.Character:FindFirstChildOfClass("Humanoid")
                    if tRoot and tHum and tHum.Health > 0
                       and (tRoot.Position - root.Position).Magnitude <= Killaura.Range then
                        lastSwing = now
                        Killaura.Attack(player.Character)
                        break
                    end
                end
            end
        end)
    end,
    Disable = function()
        if auraConn then auraConn:Disconnect() auraConn = nil end
    end,
})

-- GUI --------------------------------------------------------------------
local gui, frame, guiConns = nil, nil, {}

local function attachGui(screenGui)
    local candidates = {}
    if gethui then
        local ok, h = pcall(gethui)
        if ok and h then table.insert(candidates, h) end
    end
    local okCg, coreGui = pcall(function() return game:GetService("CoreGui") end)
    if okCg and coreGui then table.insert(candidates, coreGui) end
    local pg = Players.LocalPlayer and Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if pg then table.insert(candidates, pg) end
    for _, parent in ipairs(candidates) do
        local ok = pcall(function() screenGui.Parent = parent end)
        if ok and screenGui.Parent == parent then return true end
    end
    return false
end

local function isPointer(i)
    return i.UserInputType == Enum.UserInputType.MouseButton1
        or i.UserInputType == Enum.UserInputType.Touch
end

local function step(n, label, fn)
    print(("[PichusV4] gui step %d: %s"):format(n, label))
    local ok, err = pcall(fn)
    if not ok then error(("gui step %d (%s) failed: %s"):format(n, label, tostring(err)), 0) end
end

-- Right Shift lives on the hub, so it works even if the GUI build fails
table.insert(Hub.Connections, UserInputService.InputBegan:Connect(function(i)
    if i.KeyCode == Enum.KeyCode.RightShift and not UserInputService:GetFocusedTextBox() then
        print("[PichusV4] RightShift pressed, frame =", frame ~= nil)
        if frame then frame.Visible = not frame.Visible end
    end
end))

Hub.Register("Gui", {
    Enable = function()
        if gui then return end
        local title, toggle, label, track, fill

        step(1, "create ScreenGui", function()
            gui = Instance.new("ScreenGui")
            gui.Name = "PichusV4"
            gui.ResetOnSpawn = false
            gui.DisplayOrder = 999
        end)
        step(2, "parent ScreenGui", function()
            if not attachGui(gui) then error("no parent accepted the GUI") end
        end)
        step(3, "window frame", function()
            frame = Instance.new("Frame")
            frame.Size = UDim2.fromOffset(240, 140)
            frame.Position = UDim2.fromOffset(60, 140)
            frame.BackgroundColor3 = Color3.fromRGB(30, 24, 38)
            frame.BorderSizePixel = 0
            frame.Visible = true
            frame.Parent = gui
            Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 8)
        end)
        step(4, "title, toggle, slider widgets", function()
            title = Instance.new("TextLabel")
            title.Size = UDim2.new(1, 0, 0, 30)
            title.BackgroundTransparency = 1
            title.Text = "Pichus V4  [RShift]"
            title.TextColor3 = Color3.fromRGB(255, 190, 230)
            title.Font = Enum.Font.GothamBold
            title.TextSize = 16
            title.Parent = frame

            toggle = Instance.new("TextButton")
            toggle.Size = UDim2.new(1, -20, 0, 32)
            toggle.Position = UDim2.fromOffset(10, 38)
            toggle.BackgroundColor3 = Color3.fromRGB(70, 50, 90)
            toggle.TextColor3 = Color3.new(1, 1, 1)
            toggle.Font = Enum.Font.Gotham
            toggle.TextSize = 14
            toggle.Text = "Killaura: OFF"
            toggle.Parent = frame
            Instance.new("UICorner", toggle).CornerRadius = UDim.new(0, 6)

            label = Instance.new("TextLabel")
            label.Size = UDim2.new(1, -20, 0, 20)
            label.Position = UDim2.fromOffset(10, 80)
            label.BackgroundTransparency = 1
            label.TextXAlignment = Enum.TextXAlignment.Left
            label.TextColor3 = Color3.new(1, 1, 1)
            label.Font = Enum.Font.Gotham
            label.TextSize = 13
            label.Parent = frame

            track = Instance.new("Frame")
            track.Size = UDim2.new(1, -20, 0, 8)
            track.Position = UDim2.fromOffset(10, 110)
            track.BackgroundColor3 = Color3.fromRGB(70, 50, 90)
            track.BorderSizePixel = 0
            track.Parent = frame
            Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)

            fill = Instance.new("Frame")
            fill.BackgroundColor3 = Color3.fromRGB(255, 150, 210)
            fill.BorderSizePixel = 0
            fill.Parent = track
            Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)
        end)

        local function refresh()
            local alpha = (Killaura.Range - KILLAURA_MIN_RANGE) / (KILLAURA_MAX_RANGE - KILLAURA_MIN_RANGE)
            fill.Size = UDim2.new(alpha, 0, 1, 0)
            label.Text = ("Attack range: %d studs (max %d)"):format(Killaura.Range, KILLAURA_MAX_RANGE)
        end

        step(5, "inputs", function()
            refresh()
            local sliding, dragging, dragStart, startPos = false, false, nil, nil
            local function fromInput(x)
                local alpha = math.clamp((x - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
                setRange(KILLAURA_MIN_RANGE + alpha * (KILLAURA_MAX_RANGE - KILLAURA_MIN_RANGE))
                refresh()
            end
            table.insert(guiConns, track.InputBegan:Connect(function(i)
                if isPointer(i) then sliding = true fromInput(i.Position.X) end
            end))
            table.insert(guiConns, title.InputBegan:Connect(function(i)
                if isPointer(i) then dragging, dragStart, startPos = true, i.Position, frame.Position end
            end))
            table.insert(guiConns, UserInputService.InputChanged:Connect(function(i)
                local moving = i.UserInputType == Enum.UserInputType.MouseMovement
                    or i.UserInputType == Enum.UserInputType.Touch
                if not moving then return end
                if sliding then fromInput(i.Position.X) end
                if dragging then
                    local d = i.Position - dragStart
                    frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X,
                                               startPos.Y.Scale, startPos.Y.Offset + d.Y)
                end
            end))
            table.insert(guiConns, UserInputService.InputEnded:Connect(function(i)
                if isPointer(i) then sliding, dragging = false, false end
            end))
            table.insert(guiConns, toggle.MouseButton1Click:Connect(function()
                Hub.Set("Killaura", not Hub.Modules.Killaura.on)
                toggle.Text = "Killaura: " .. (Hub.Modules.Killaura.on and "ON" or "OFF")
            end))
        end)
        print("[PichusV4] gui built, all 5 steps ok")
    end,
    Disable = function()
        for _, c in ipairs(guiConns) do c:Disconnect() end
        table.clear(guiConns)
        if gui then gui:Destroy() gui = nil end
        frame = nil
    end,
})

Hub.Set("Gui", true)
print("[PichusV4] loaded, gui =", gui ~= nil)
Hub.Notify("Pichus V4", "loaded - RightShift toggles the menu", 3)
return Hub
