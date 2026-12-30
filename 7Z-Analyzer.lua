-- 7Z Analyzer: pemeriksa berbasis aturan (bukan AI). Hanya membaca, tidak mengirim remote apa pun.
local URL = "https://raw.githubusercontent.com/riskihusenaliakbar-bit/7z-patched/refs/heads/main/7Z-HUB-patched.lua"
local REPORT = "7Z-analisis.txt"

local lines, count = {}, { OK = 0, MASALAH = 0, CEK = 0 }
local function add(level, msg)
    count[level] = count[level] + 1
    table.insert(lines, "[" .. level .. "] " .. msg)
end
local function section(name, fn)
    table.insert(lines, "\n== " .. name .. " ==")
    local ok, err = pcall(fn)
    if not ok then add("CEK", "pemeriksaan ini gagal: " .. tostring(err)) end
end

local RS = game:GetService("ReplicatedStorage")
local src

section("File script", function()
    local ok, res = pcall(game.HttpGet, game, URL)
    if not ok then return add("MASALAH", "gagal unduh dari GitHub: " .. tostring(res)) end
    src = res
    add("OK", "terunduh " .. #src .. " byte")
    local fn, err = loadstring(src)
    if fn then add("OK", "kompilasi lolos") else add("MASALAH", "gagal kompilasi: " .. tostring(err)) end
    if isfile and readfile and isfile("7Z-HUB-patched.lua") then
        if readfile("7Z-HUB-patched.lua") == src then
            add("OK", "file lokal sama dengan GitHub")
        else
            add("CEK", "file lokal beda dengan GitHub (dipakai saat muat ulang setelah teleport)")
        end
    else
        add("CEK", "file lokal tidak ada: script tidak muncul lagi setelah teleport")
    end
end)

section("Fitur executor", function()
    local list = {
        { "readfile", readfile }, { "writefile", writefile }, { "isfile", isfile },
        { "queue_on_teleport", queue_on_teleport }, { "gethui", gethui }, { "firesignal", firesignal },
        { "getconnections", getconnections }, { "firetouchinterest", firetouchinterest },
        { "fireproximityprompt", fireproximityprompt }, { "setclipboard", setclipboard },
    }
    for _, item in ipairs(list) do
        if type(item[2]) == "function" then add("OK", item[1])
        else add("MASALAH", item[1] .. " tidak didukung executor") end
    end
end)

local mods = {}
section("Modul game", function()
    local paths = {
        "Client.Manager.RaidsManager", "Client.Manager.EnemyManager", "Client.Manager.MapManager",
        "Share.Manager.AgentManager", "Client.Services.BattleService", "Client.Manager.PlayerManager",
        "Client.Manager.UIManager", "Share.Manager.ProtocolManager", "Client.Manager.TipsManager",
        "Share.Manager.ConfigManager", "Share.PlayerEntityHelper", "Client.Manager.SoundManager",
    }
    for _, path in ipairs(paths) do
        local name = path:match("[^.]+$")
        local ok, res = pcall(function()
            local node = RS.Scripts
            for part in path:gmatch("[^.]+") do node = node[part] end
            return require(node)
        end)
        if ok and res then
            mods[name] = res
            add("OK", name)
        else
            add("MASALAH", name .. " tidak bisa dimuat: " .. tostring(res))
        end
    end
end)

local function missingNames(pattern, exists)
    local seen, missing, total = {}, {}, 0
    for name in src:gmatch(pattern) do
        if not seen[name] then
            seen[name] = true
            total = total + 1
            if not exists(name) then table.insert(missing, name) end
        end
    end
    table.sort(missing)
    return missing, total
end

section("Remote dan protocol yang dipakai script", function()
    if not src then return add("CEK", "dilewati, file tidak terunduh") end
    local remotes = RS:FindFirstChild("Remotes")
    local protocols = mods.ProtocolManager and mods.ProtocolManager.Protocols
    local checks = {
        { "Remote", "Remotes%.([%a_][%w_]*)", remotes and function(n) return remotes:FindFirstChild(n) ~= nil end },
        { "Protocol", "ProtocolManager%.Protocols%.([%a_][%w_]*)", protocols and function(n) return protocols[n] ~= nil end },
    }
    for _, c in ipairs(checks) do
        if not c[3] then
            add("MASALAH", "daftar " .. c[1] .. " tidak ditemukan")
        else
            local missing, total = missingNames(c[2], c[3])
            if #missing == 0 then add("OK", total .. " " .. c[1] .. " semuanya ada")
            else
                add("CEK", #missing .. " dari " .. total .. " " .. c[1] .. " tidak ada (bisa jadi hanya jalur cadangan): "
                    .. table.concat(missing, ", "))
            end
        end
    end
end)

local function row(name, id)
    local cfg = mods.ConfigManager.GetConfig(name)
    local ok, res = pcall(function()
        return cfg.TryGetDataById and cfg:TryGetDataById(id) or cfg:GetDataById(id)
    end)
    return ok and res or nil
end

section("ID raid map 1-22 dibanding config game", function()
    local bad = {}
    for map = 1, 22 do
        local id = 930000 + (map - 1) * 10 + 1
        local r = row("Raids", id)
        if not r then table.insert(bad, "map " .. map .. " (id " .. id .. " tidak ada)")
        elseif tonumber(r.EnterMapId) ~= 50000 + map then
            table.insert(bad, "map " .. map .. " (EnterMapId " .. tostring(r.EnterMapId) .. ")")
        end
    end
    if #bad == 0 then add("OK", "tier [D] semua map cocok")
    else add("MASALAH", "tidak cocok: " .. table.concat(bad, "; ")) end
end)

section("Event aktif", function()
    local found = false
    for id, r in pairs(mods.ConfigManager.GetConfig("LimitedActivity").data) do
        local s, f = tonumber(r.StartTime), tonumber(r.EndTime)
        if r.Enabled == 1 and s and f and os.time() >= s and os.time() < f then
            found = true
            add("OK", string.format("id %s berakhir dalam %.1f jam", tostring(id), (f - os.time()) / 3600))
        end
    end
    if not found then add("CEK", "tidak ada event aktif menurut config") end
end)

section("Error tercatat di console", function()
    local seen, n = {}, 0
    local history = game:GetService("LogService"):GetLogHistory()
    for i = #history, 1, -1 do
        local entry = history[i]
        local msg = tostring(entry.message)
        local isOurs = msg:find("7Z", 1, true) or msg:find('[string "', 1, true)
        if isOurs and entry.messageType ~= Enum.MessageType.MessageOutput and not seen[msg] then
            seen[msg] = true
            n = n + 1
            add("CEK", msg:sub(1, 200))
            if n >= 10 then break end
        end
    end
    if n == 0 then add("OK", "tidak ada error script di riwayat console") end
end)

section("Kekurangan yang sudah diketahui (hasil baca kode, bukan deteksi otomatis)", function()
    add("CEK", "loop raid kemungkinan mengirim paket serangan dobel (cek dengan remote spy)")
    add("CEK", "jumlah kill di tab Info terhitung dobel")
    add("CEK", "masuk raid red gate, Christmas, dan map 1-12 belum terbukti di game")
    add("CEK", "Skill Bug tidak punya pelepas mob hantu seperti Farm")
end)

local report = string.format("LAPORAN 7Z: %d OK, %d MASALAH, %d CEK\n", count.OK, count.MASALAH, count.CEK)
    .. table.concat(lines, "\n")
print(report)
if writefile then pcall(writefile, REPORT, report) end

local parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
if parent:FindFirstChild("AnalyzerGUI") then parent.AnalyzerGUI:Destroy() end
local gui = Instance.new("ScreenGui")
gui.Name, gui.ResetOnSpawn, gui.DisplayOrder, gui.Parent = "AnalyzerGUI", false, 1000000, parent
local frame = Instance.new("Frame")
frame.Size, frame.Position = UDim2.new(0.7, 0, 0.7, 0), UDim2.new(0.15, 0, 0.15, 0)
frame.BackgroundColor3, frame.Parent = Color3.fromRGB(18, 18, 24), gui
local scroll = Instance.new("ScrollingFrame")
scroll.Size, scroll.Position = UDim2.new(1, -12, 1, -48), UDim2.new(0, 6, 0, 6)
scroll.BackgroundTransparency, scroll.CanvasSize = 1, UDim2.new()
scroll.AutomaticCanvasSize, scroll.Parent = Enum.AutomaticSize.Y, frame
local label = Instance.new("TextLabel")
label.Size, label.AutomaticSize = UDim2.new(1, -8, 0, 0), Enum.AutomaticSize.Y
label.BackgroundTransparency, label.TextColor3 = 1, Color3.new(1, 1, 1)
label.TextWrapped, label.TextSize, label.Font = true, 13, Enum.Font.Code
label.TextXAlignment, label.Text, label.Parent = Enum.TextXAlignment.Left, report, scroll
local function button(text, x, onClick)
    local b = Instance.new("TextButton")
    b.Size, b.Position = UDim2.new(0.5, -9, 0, 32), UDim2.new(x, 6, 1, -38)
    b.BackgroundColor3, b.TextColor3 = Color3.fromRGB(40, 60, 90), Color3.new(1, 1, 1)
    b.Text, b.Parent = text, frame
    b.MouseButton1Click:Connect(function() onClick(b) end)
end
button("Salin laporan", 0, function(b)
    b.Text = (setclipboard and pcall(setclipboard, report)) and "Tersalin" or "Tidak didukung"
end)
button("Tutup", 0.5, function() gui:Destroy() end)
