-- 7Z Roll: auto tekan tombol roll milik game + rekam perintah yang dikirim saat roll.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
local FILE = "7Z-roll-rekam.json"
local LIMITS, DELAYS = { 10, 50, 100, 500 }, { 0.5, 1, 2 }

if _G.sevenZRollStop then _G.sevenZRollStop() end

local picked, picking, running = nil, false, false
local limitIdx, delayIdx = 1, 2
local recording, records = nil, {}
local alive, conns = true, {}

-- ---------- perekam ----------
local function safe(v, depth)
    local t = typeof(v)
    if t == "string" or t == "boolean" then return v end
    if t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return tostring(v) end
        return v
    end
    if t == "table" and depth < 4 then
        local out = {}
        for k, x in pairs(v) do out[tostring(k)] = safe(x, depth + 1) end
        return out
    end
    if t == "Instance" then return v:GetFullName() end
    return tostring(v)
end

local function note(kind, name, args, result)
    if recording and #recording.calls < 40 then
        table.insert(recording.calls, {
            kind = kind, name = tostring(name), args = safe(args, 0), result = safe(result, 0),
        })
    end
end

local pm, oldSend
pcall(function()
    pm = require(RS.Scripts.Share.Manager.ProtocolManager)
    oldSend = pm.SendMessage
    pm.SendMessage = function(name, ...)
        local res = table.pack(oldSend(name, ...))
        if alive then pcall(note, "protocol", name, { ... }, { table.unpack(res, 1, res.n) }) end
        return table.unpack(res, 1, res.n)
    end
end)

if hookmetamethod and getnamecallmethod and not _G.sevenZRollHooked then
    local old
    old = hookmetamethod(game, "__namecall", function(self, ...)
        local method = getnamecallmethod()
        if (method == "FireServer" or method == "InvokeServer") and _G.sevenZRollNote then
            local args = { ... }
            task.defer(_G.sevenZRollNote, method, self, args)
        end
        return old(self, ...)
    end)
    _G.sevenZRollHooked = true
end
_G.sevenZRollNote = function(method, remote, args)
    pcall(note, method, remote:GetFullName(), args, nil)
end

-- ---------- GUI ----------
local gui = Instance.new("ScreenGui")
gui.Name, gui.ResetOnSpawn, gui.DisplayOrder, gui.Parent = "SevenZRoll", false, 1000000, pg
local frame = Instance.new("Frame")
frame.Size, frame.Position = UDim2.new(0, 210, 0, 232), UDim2.new(0, 8, 0.3, 0)
frame.BackgroundColor3, frame.Active, frame.Draggable = Color3.fromRGB(22, 22, 28), true, true
frame.Parent = gui

local function make(class, y, h, text)
    local o = Instance.new(class)
    o.Size, o.Position = UDim2.new(1, -10, 0, h), UDim2.new(0, 5, 0, y)
    o.BackgroundColor3, o.TextColor3 = Color3.fromRGB(40, 48, 66), Color3.new(1, 1, 1)
    o.Font, o.TextSize, o.TextWrapped, o.Text = Enum.Font.GothamBold, 11, true, text
    o.Parent = frame
    return o
end
local status = make("TextLabel", 5, 44, "Buka mesin roll, lalu tekan 1.")
local pickBtn = make("TextButton", 54, 28, "1. Pilih tombol roll")
local limitBtn = make("TextButton", 85, 28, "")
local delayBtn = make("TextButton", 116, 28, "")
local startBtn = make("TextButton", 147, 28, "2. START")
local copyBtn = make("TextButton", 178, 22, "Salin rekaman")
local closeBtn = make("TextButton", 204, 22, "Tutup")

local function refresh()
    limitBtn.Text = "Jumlah tekan: " .. LIMITS[limitIdx]
    delayBtn.Text = "Jeda: " .. DELAYS[delayIdx] .. " detik"
    startBtn.Text = running and "STOP" or "2. START"
end
refresh()

local function shown(obj)
    local node = obj
    while node do
        if node:IsA("GuiObject") and not node.Visible then return false end
        if node:IsA("LayerCollector") then return node.Enabled end
        node = node.Parent
    end
    return false
end

-- satu sinyal saja per tekan, supaya tidak roll dobel
local function press(btn)
    if not firesignal then return false, "executor tidak punya firesignal" end
    for _, name in ipairs({ "Activated", "MouseButton1Click", "MouseButton1Down" }) do
        local signal = btn[name]
        local ok, list = pcall(function() return getconnections and getconnections(signal) end)
        if not getconnections or (ok and list and #list > 0) then
            firesignal(signal)
            return true
        end
    end
    return false, "tombol ini tidak punya handler klik yang terbaca"
end

local function save()
    if writefile then pcall(writefile, FILE, HttpService:JSONEncode(records)) end
end

table.insert(conns, UIS.InputBegan:Connect(function(input)
    if not picking then return end
    local t = input.UserInputType
    if t ~= Enum.UserInputType.Touch and t ~= Enum.UserInputType.MouseButton1 then return end
    for _, obj in ipairs(pg:GetGuiObjectsAtPosition(input.Position.X, input.Position.Y)) do
        if obj:IsDescendantOf(gui) then return end
        if obj:IsA("GuiButton") then
            picked, picking = obj, false
            local rec = { button = obj:GetFullName(), at = os.time(), calls = {} }
            recording = rec
            status.Text = "Tombol terpilih: " .. obj.Name .. ". Merekam 3 detik..."
            task.delay(3, function()
                recording = nil
                table.insert(records, rec)
                save()
                status.Text = "Siap. Terekam " .. #rec.calls .. " perintah. Tekan START."
            end)
            return
        end
    end
end))

pickBtn.MouseButton1Click:Connect(function()
    running, picking = false, true
    refresh()
    status.Text = "Sekarang tekan 'Putar ulang' di game (terpakai 1 kali roll)."
end)
limitBtn.MouseButton1Click:Connect(function()
    limitIdx = limitIdx % #LIMITS + 1
    refresh()
end)
delayBtn.MouseButton1Click:Connect(function()
    delayIdx = delayIdx % #DELAYS + 1
    refresh()
end)

startBtn.MouseButton1Click:Connect(function()
    if running then
        running = false
        return refresh()
    end
    if not picked or recording then
        status.Text = "Pilih tombol dulu dan tunggu rekaman selesai."
        return
    end
    running = true
    refresh()
    local token = picked
    task.spawn(function()
        local done, why = 0, "jumlah tercapai"
        while done < LIMITS[limitIdx] do
            if not (running and alive and picked == token) then why = "dihentikan" break end
            if not (token.Parent and shown(token)) then why = "panel mesin tertutup" break end
            local ok, err = press(token)
            if not ok then why = err break end
            done = done + 1
            status.Text = "Menekan " .. done .. "/" .. LIMITS[limitIdx]
            task.wait(DELAYS[delayIdx])
        end
        running = false
        refresh()
        status.Text = "Selesai: " .. done .. "x (" .. why .. ")"
    end)
end)

copyBtn.MouseButton1Click:Connect(function()
    local ok = setclipboard and pcall(setclipboard, HttpService:JSONEncode(records))
    status.Text = ok and ("Tersalin: " .. #records .. " rekaman") or "Gagal menyalin, ambil file " .. FILE
end)

_G.sevenZRollStop = function()
    alive, running, picking, recording = false, false, false, nil
    for _, c in ipairs(conns) do c:Disconnect() end
    if pm and oldSend then pm.SendMessage = oldSend end
    gui:Destroy()
    _G.sevenZRollStop = nil
end
closeBtn.MouseButton1Click:Connect(function() _G.sevenZRollStop() end)
