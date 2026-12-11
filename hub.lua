--// Potato Empire - Scythe-Scaled Harvest, Till/Plant, Best Potato, Sell & Fast Eggs //--
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreGui = game:GetService("CoreGui")
local VirtualUser = game:GetService("VirtualUser")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local myUserId = player.UserId

-- ==========================================
-- 1. CONFIG & PERSISTENT STATE
-- ==========================================
getgenv().PEExactConfig = getgenv().PEExactConfig or {
	AutoHarvest = false,
	AnyRangeHarvest = true,     -- true = harvest ripe owned crops anywhere; false = strictly within scythe radius
	AutoTillPlant = false,
	AutoReplaceBestPotato = false,
	AutoSell = false,
	AutoHatch = false,
	AutoSkipHatch = true,
	EggType = "Royal",
	HatchAmount = 1,
	HatchDelay = 0.12,
	BaseBatch = 60,
	AntiAfk = true,
}
local CFG = getgenv().PEExactConfig

local state = getgenv().__PEExactState or {
	loopsStarted = false,
	bestPotatoId = "Potato",
	detectedScythe = "None (1x1)",
	scytheRadius = 8,
	scytheMult = 1,
	stats = {
		harvested = 0,
		planted = 0,
		sold = 0,
		hatched = 0,
	},
}
getgenv().__PEExactState = state

local function getRemote(name)
	return ReplicatedStorage:FindFirstChild(name, true)
end

local function fireBtn(btn)
	if not btn or not btn:IsA("GuiButton") or not btn.Visible then
		return false
	end
	local ok = false
	if type(getconnections) == "function" then
		for _, conn in ipairs(getconnections(btn.Activated)) do
			pcall(function() conn:Fire() end)
			ok = true
		end
		for _, conn in ipairs(getconnections(btn.MouseButton1Click)) do
			pcall(function() conn:Fire() end)
			ok = true
		end
	end
	return ok
end

local function parsePrice(str)
	local clean = (str or ""):gsub(",", "")
	local num, suf = clean:match("%$?([%d%.]+)%s*([KMBT]?)")
	local v = tonumber(num)
	if not v then return 0 end
	local mult = { K = 1e3, M = 1e6, B = 1e9, T = 1e12 }
	return v * (mult[suf] or 1)
end

-- ==========================================
-- 2. SCYTHE DETECTION & AREA SCALING
-- ==========================================
local SCYTHE_TIERS = {
	{ key = "GOD",      radius = 85, mult = 6, label = "God Scythe" },
	{ key = "GALAXY",   radius = 70, mult = 5, label = "Galaxy Scythe" },
	{ key = "VOID",     radius = 65, mult = 5, label = "Void Scythe" },
	{ key = "SOLAR",    radius = 60, mult = 4, label = "Solar Scythe" },
	{ key = "RUBY",     radius = 50, mult = 4, label = "Ruby Scythe" },
	{ key = "EMERALD",  radius = 45, mult = 3.5, label = "Emerald Scythe" },
	{ key = "DIAMOND",  radius = 40, mult = 3, label = "Diamond Scythe" },
	{ key = "GOLDEN",   radius = 32, mult = 2.5, label = "Golden Scythe" },
	{ key = "GOLD",     radius = 32, mult = 2.5, label = "Gold Scythe" },
	{ key = "IRON",     radius = 22, mult = 2, label = "Iron Scythe" },
	{ key = "STEEL",    radius = 24, mult = 2, label = "Steel Scythe" },
	{ key = "STONE",    radius = 16, mult = 1.5, label = "Stone Scythe" },
	{ key = "WOOD",     radius = 12, mult = 1.25, label = "Wooden Scythe" },
}

local function detectEquippedScythe()
	local char = player.Character
	local sources = {}

	if char then
		for _, item in ipairs(char:GetChildren()) do
			if item:IsA("Tool") or item:IsA("Model") then
				table.insert(sources, item.Name)
			end
		end
		for attrName, attrVal in pairs(char:GetAttributes()) do
			if tostring(attrName):upper():find("SCYTHE", 1, true) then
				table.insert(sources, tostring(attrVal))
			end
		end
	end

	for attrName, attrVal in pairs(player:GetAttributes()) do
		if tostring(attrName):upper():find("SCYTHE", 1, true) then
			table.insert(sources, tostring(attrVal))
		end
	end

	local joined = table.concat(sources, " "):upper()
	for _, tier in ipairs(SCYTHE_TIERS) do
		if joined:find(tier.key, 1, true) then
			state.detectedScythe = tier.label
			state.scytheRadius = tier.radius
			state.scytheMult = tier.mult
			return tier.label, tier.radius, tier.mult
		end
	end

	if joined:find("SCYTHE", 1, true) then
		state.detectedScythe = "Scythe"
		state.scytheRadius = 18
		state.scytheMult = 1.5
		return "Scythe", 18, 1.5
	end

	state.detectedScythe = "None (1x1)"
	state.scytheRadius = 8
	state.scytheMult = 1
	return "None (1x1)", 8, 1
end

local function getCropPosition(crop)
	if crop:IsA("BasePart") then
		return crop.Position
	elseif crop:IsA("Model") then
		local pivot = crop:GetPivot()
		return pivot.Position
	end
	local part = crop:FindFirstChildWhichIsA("BasePart", true)
	return part and part.Position or nil
end

-- ==========================================
-- 3. SCYTHE-BASED & ANY-RANGE HARVEST
-- ==========================================
local function isCropReady(crop)
	local readyAttr = crop:GetAttribute("Ready")
	if readyAttr == true then return true end
	if readyAttr == false then return false end
	local stage = crop:GetAttribute("Stage")
	if type(stage) == "number" and stage >= 3 then return true end
	return false
end

local function runScytheHarvest()
	local harvestEv = getRemote("HarvestCrop")
	local flightEv = getRemote("PotatoHarvestFlight")
	if not harvestEv or not harvestEv:IsA("RemoteEvent") then
		return
	end

	local cropsFolder = workspace:FindFirstChild("Crops")
	if not cropsFolder then
		return
	end

	local _, radius, mult = detectEquippedScythe()
	local maxBatch = math.floor((CFG.BaseBatch or 60) * mult)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local originPos = root and root.Position or nil

	local readyCrops = {}
	for _, crop in ipairs(cropsFolder:GetChildren()) do
		local owner = crop:GetAttribute("Owner") or crop:GetAttribute("OwnerUserId")
		if owner == myUserId and isCropReady(crop) then
			local pos = getCropPosition(crop)
			local distToPlayer = (originPos and pos) and (pos - originPos).Magnitude or 0
			if CFG.AnyRangeHarvest or (not originPos) or (distToPlayer <= radius) then
				table.insert(readyCrops, {
					crop = crop,
					pos = pos,
					dist = distToPlayer,
				})
			end
		end
	end

	-- Sort nearest first so scythe sweeps clean clusters in order
	table.sort(readyCrops, function(a, b)
		return a.dist < b.dist
	end)

	local harvestedSet = {}
	local count = 0

	for _, entry in ipairs(readyCrops) do
		if count >= maxBatch then break end
		if not harvestedSet[entry.crop] then
			-- Harvest target crop + any owned ripe crops inside its scythe sweep radius
			local cluster = { entry }
			if entry.pos then
				for _, other in ipairs(readyCrops) do
					if other.crop ~= entry.crop and not harvestedSet[other.crop] and other.pos then
						if (other.pos - entry.pos).Magnitude <= radius then
							table.insert(cluster, other)
						end
					end
				end
			end

			for _, item in ipairs(cluster) do
				if count >= maxBatch then break end
				if not harvestedSet[item.crop] then
					harvestedSet[item.crop] = true
					pcall(function()
						harvestEv:FireServer(item.crop)
					end)
					if flightEv and flightEv:IsA("RemoteEvent") then
						pcall(function()
							flightEv:FireServer(item.crop)
						end)
					end
					count += 1
				end
			end
		end
	end

	if count > 0 then
		state.stats.harvested += count
	end
end

-- ==========================================
-- 4. AUTO TILL, PLANT & REPLACE BEST POTATO
-- ==========================================
local function findBestPotatoInShopAndHotbar()
	local bestPrice = -1
	local bestOffer = nil
	local bestName = state.bestPotatoId

	local shopUI = playerGui:FindFirstChild("ShopUI")
	local catalog = shopUI and shopUI:FindFirstChild("Catalog", true)
	if catalog then
		for _, offer in ipairs(catalog:GetChildren()) do
			if offer.Name:match("^Offer_") then
				local cardText = ""
				local price = 0
				for _, lbl in ipairs(offer:GetDescendants()) do
					if lbl:IsA("TextLabel") then
						cardText = cardText .. " " .. lbl.Text
						local p = parsePrice(lbl.Text)
						if p > price then price = p end
					end
				end
				local upper = cardText:upper()
				if (upper:find("POTATO", 1, true) or upper:find("GROW", 1, true))
					and not upper:find("EGG", 1, true) and not upper:find("SCYTHE", 1, true) then
					local locked = upper:find("LOCK", 1, true) or upper:find("REBIRTH", 1, true)
					if not locked and price >= bestPrice then
						bestPrice = price
						bestOffer = offer
						bestName = offer.Name:gsub("^Offer_", "")
					end
				end
			end
		end
	end

	if bestOffer then
		local buyBtn = bestOffer:FindFirstChild("Purchase", true)
		if buyBtn and buyBtn:IsA("GuiButton") then
			fireBtn(buyBtn)
		end
		local purchaseFn = getRemote("PurchaseItem")
		if purchaseFn and purchaseFn:IsA("RemoteFunction") then
			pcall(function() purchaseFn:InvokeServer(bestName) end)
			pcall(function() purchaseFn:InvokeServer("Seeds", bestName) end)
		end
		state.bestPotatoId = bestName
	end

	local hotbar = playerGui:FindFirstChild("HotbarOnly") and playerGui.HotbarOnly:FindFirstChild("Hotbar")
	if hotbar then
		local bestSlotBtn = nil
		local bestSlotScore = -1
		for _, slot in ipairs(hotbar:GetChildren()) do
			if slot:IsA("GuiButton") then
				local slotText = ""
				for _, lbl in ipairs(slot:GetDescendants()) do
					if lbl:IsA("TextLabel") then
						slotText = slotText .. " " .. lbl.Text
					end
				end
				local u = slotText:upper()
				if u:find("POTATO", 1, true) then
					local score = (u:find("GOD", 1, true) and 500)
						or (u:find("GALAXY", 1, true) and 400)
						or (u:find("PHOENIX", 1, true) and 300)
						or (u:find("GOLDEN", 1, true) and 200)
						or 100
					if score >= bestSlotScore then
						bestSlotScore = score
						bestSlotBtn = slot
					end
				end
			end
		end
		if bestSlotBtn then
			fireBtn(bestSlotBtn)
		end
	end
end

local function runAutoTillPlantAndReplace()
	if CFG.AutoReplaceBestPotato then
		findBestPotatoInShopAndHotbar()
	end

	local farmTiles = workspace:FindFirstChild("FarmTiles")
	if not farmTiles then return end

	local tillEv = getRemote("TillTile")
	local plantEv = getRemote("PlantSeed")
	local replaceEv = getRemote("ReplaceCrop")
	local count = 0
	local maxBatch = math.floor((CFG.BaseBatch or 60) * (state.scytheMult or 1))

	for _, strip in ipairs(farmTiles:GetChildren()) do
		if count >= maxBatch then break end
		for _, tile in ipairs(strip:GetChildren()) do
			if count >= maxBatch then break end
			if tile:GetAttribute("OwnerUserId") == myUserId then
				local tilled = tile:GetAttribute("Tilled")
				local planted = tile:GetAttribute("Planted")

				if tilled == false and tillEv and tillEv:IsA("RemoteEvent") then
					pcall(function() tillEv:FireServer(tile) end)
					count += 1
				elseif planted == false and plantEv and plantEv:IsA("RemoteEvent") then
					pcall(function()
						plantEv:FireServer(tile, state.bestPotatoId)
						plantEv:FireServer(tile)
					end)
					count += 1
				elseif CFG.AutoReplaceBestPotato and replaceEv and replaceEv:IsA("RemoteEvent") then
					pcall(function()
						replaceEv:FireServer(tile, state.bestPotatoId)
					end)
				end
			end
		end
	end

	if count > 0 then
		state.stats.planted += count
	end
end

-- ==========================================
-- 5. AUTO SELL & FAST EGG HATCH
-- ==========================================
local function runAutoSell()
	local sold = false
	local sellAllEv = getRemote("SellAll")
	if sellAllEv and sellAllEv:IsA("RemoteEvent") then
		pcall(function() sellAllEv:FireServer() end)
		sold = true
	end

	local shopUI = playerGui:FindFirstChild("ShopUI")
	local sellBtn = shopUI and shopUI:FindFirstChild("SellHolderButton", true)
	if sellBtn and fireBtn(sellBtn) then
		sold = true
	end

	if sold then
		state.stats.sold += 1
	end
end

local function skipEggAnimations()
	if not CFG.AutoSkipHatch then return end
	local hatchScene = playerGui:FindFirstChild("EggHatchScene")
	if hatchScene then
		local tapBtn = hatchScene:FindFirstChild("TapAnywhere", true)
		if tapBtn then
			for _ = 1, 4 do
				fireBtn(tapBtn)
			end
		end
		local awesomeBtn = hatchScene:FindFirstChild("Awesome", true)
		if awesomeBtn then
			fireBtn(awesomeBtn)
		end
	end
end

local function runFastEggHatch()
	skipEggAnimations()

	local mult = tonumber(CFG.HatchAmount) or 1
	local didHatch = false

	local shopUI = playerGui:FindFirstChild("ShopUI")
	local catalog = shopUI and shopUI:FindFirstChild("Catalog", true)
	if catalog then
		for _, offer in ipairs(catalog:GetChildren()) do
			if offer.Name:match("^Offer_") then
				local isTargetEgg = offer.Name:upper():find((CFG.EggType or "ROYAL"):upper(), 1, true)
				local hasEggText = false
				for _, lbl in ipairs(offer:GetDescendants()) do
					if lbl:IsA("TextLabel") and lbl.Text:upper():find("EGG", 1, true) then
						hasEggText = true
						break
					end
				end
				if isTargetEgg or hasEggText then
					local buyBtn = offer:FindFirstChild("Purchase", true)
					if buyBtn and fireBtn(buyBtn) then
						didHatch = true
						break
					end
				end
			end
		end
	end

	local purchaseFn = getRemote("PurchaseItem")
	local shopReqFn = getRemote("ShopRequest")
	local eggId = (CFG.EggType or "Royal") .. "Egg"

	if purchaseFn and purchaseFn:IsA("RemoteFunction") then
		pcall(function() purchaseFn:InvokeServer(eggId, mult) end)
		pcall(function() purchaseFn:InvokeServer("Eggs", eggId, mult) end)
		didHatch = true
	end
	if shopReqFn and shopReqFn:IsA("RemoteFunction") then
		pcall(function() shopReqFn:InvokeServer("Purchase", eggId, mult) end)
		didHatch = true
	end

	skipEggAnimations()

	if didHatch then
		state.stats.hatched += 1
	end
end

-- ==========================================
-- 6. BACKGROUND LOOPS
-- ==========================================
if not state.loopsStarted then
	state.loopsStarted = true

	task.spawn(function()
		while true do
			detectEquippedScythe()
			if CFG.AutoHarvest then runScytheHarvest() end
			if CFG.AutoTillPlant or CFG.AutoReplaceBestPotato then runAutoTillPlantAndReplace() end
			task.wait(0.2)
		end
	end)

	task.spawn(function()
		while true do
			if CFG.AutoSell then runAutoSell() end
			task.wait(0.85)
		end
	end)

	task.spawn(function()
		while true do
			if CFG.AutoHatch then
				runFastEggHatch()
				task.wait(math.clamp(tonumber(CFG.HatchDelay) or 0.12, 0.06, 1.5))
			else
				if CFG.AutoSkipHatch then skipEggAnimations() end
				task.wait(0.2)
			end
		end
	end)

	task.spawn(function()
		while true do
			task.wait(180)
			if CFG.AntiAfk then
				pcall(function()
					VirtualUser:CaptureController()
					VirtualUser:ClickButton2(Vector2.new())
				end)
			end
		end
	end)
end

player.Idled:Connect(function()
	if CFG.AntiAfk then
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end)
	end
end)

-- ==========================================
-- 7. COMPACT MINIMIZABLE HUB UI
-- ==========================================
local oldGui = CoreGui:FindFirstChild("PotatoEmpireExactHub")
if oldGui then oldGui:Destroy() end

local gui = Instance.new("ScreenGui")
gui.Name = "PotatoEmpireExactHub"
gui.ResetOnSpawn = false
pcall(function() gui.Parent = CoreGui end)
if not gui.Parent then gui.Parent = playerGui end

local miniPill = Instance.new("TextButton")
miniPill.Size = UDim2.fromOffset(154, 36)
miniPill.Position = UDim2.new(1, -170, 0.14, 0)
miniPill.BackgroundColor3 = Color3.fromRGB(24, 28, 38)
miniPill.Text = "POTATO HUB [OPEN]"
miniPill.TextColor3 = Color3.fromRGB(245, 248, 255)
miniPill.TextSize = 11
miniPill.Font = Enum.Font.GothamBold
miniPill.Active = true
miniPill.Draggable = true
miniPill.Visible = false
miniPill.Parent = gui
Instance.new("UICorner", miniPill).CornerRadius = UDim.new(0, 18)

local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(382, 385)
main.Position = UDim2.new(0.5, -191, 0.5, -192)
main.BackgroundColor3 = Color3.fromRGB(16, 18, 24)
main.BorderSizePixel = 0
main.Active = true
main.Draggable = true
main.Parent = gui
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 14)

local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 36)
topBar.BackgroundColor3 = Color3.fromRGB(24, 28, 38)
topBar.BorderSizePixel = 0
topBar.Parent = main
Instance.new("UICorner", topBar).CornerRadius = UDim.new(0, 14)

local titleLbl = Instance.new("TextLabel")
titleLbl.Size = UDim2.new(1, -92, 1, 0)
titleLbl.Position = UDim2.fromOffset(12, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "POTATO EMPIRE  |  SCYTHE HUB"
titleLbl.TextColor3 = Color3.fromRGB(245, 248, 255)
titleLbl.TextSize = 12
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = topBar

local minBtn = Instance.new("TextButton")
minBtn.Size = UDim2.fromOffset(70, 24)
minBtn.Position = UDim2.new(1, -78, 0, 6)
minBtn.BackgroundColor3 = Color3.fromRGB(45, 52, 68)
minBtn.Text = "MINIMIZE"
minBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
minBtn.TextSize = 10
minBtn.Font = Enum.Font.GothamBold
minBtn.Parent = topBar
Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 8)
minBtn.MouseButton1Click:Connect(function() main.Visible = false; miniPill.Visible = true end)
miniPill.MouseButton1Click:Connect(function() miniPill.Visible = false; main.Visible = true end)

local body = Instance.new("ScrollingFrame")
body.Size = UDim2.new(1, -14, 1, -44)
body.Position = UDim2.fromOffset(7, 40)
body.BackgroundTransparency = 1
body.BorderSizePixel = 0
body.ScrollBarThickness = 4
body.CanvasSize = UDim2.new(0, 0, 0, 0)
body.AutomaticCanvasSize = Enum.AutomaticSize.Y
body.Parent = main

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 6)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = body

local function addToggle(label, getter, setter)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -4, 0, 31)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 11
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Parent = body
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 8)
	local function sync()
		local on = getter()
		btn.Text = string.format("%s: %s", label, on and "ON" or "OFF")
		btn.BackgroundColor3 = on and Color3.fromRGB(32, 132, 78) or Color3.fromRGB(44, 48, 60)
	end
	sync()
	btn.MouseButton1Click:Connect(function()
		setter(not getter())
		sync()
	end)
end

addToggle("AUTO HARVEST", function() return CFG.AutoHarvest end, function(v) CFG.AutoHarvest = v end)
addToggle("ANY-RANGE HARVEST (OFF = SCYTHE RADIUS)", function() return CFG.AnyRangeHarvest end, function(v) CFG.AnyRangeHarvest = v end)
addToggle("AUTO TILL + PLANT", function() return CFG.AutoTillPlant end, function(v) CFG.AutoTillPlant = v end)
addToggle("AUTO BUY & REPLACE BEST POTATO", function() return CFG.AutoReplaceBestPotato end, function(v) CFG.AutoReplaceBestPotato = v end)
addToggle("AUTO SELL (INSTANT)", function() return CFG.AutoSell end, function(v) CFG.AutoSell = v end)
addToggle("AUTO OPEN EGGS (FAST)", function() return CFG.AutoHatch end, function(v) CFG.AutoHatch = v end)
addToggle("AUTO TAP & SKIP EGG POPUP", function() return CFG.AutoSkipHatch end, function(v) CFG.AutoSkipHatch = v end)

local multBtn = Instance.new("TextButton")
multBtn.Size = UDim2.new(1, -4, 0, 31)
multBtn.BackgroundColor3 = Color3.fromRGB(52, 74, 132)
multBtn.Font = Enum.Font.GothamBold
multBtn.TextSize = 11
multBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
multBtn.Parent = body
Instance.new("UICorner", multBtn).CornerRadius = UDim.new(0, 8)

local amounts = { 1, 3, 10, 100 }
local function syncMult()
	multBtn.Text = string.format("EGG OPEN COUNT: %dX (DELAY %.2fs)", CFG.HatchAmount or 1, CFG.HatchDelay or 0.12)
end
syncMult()
multBtn.MouseButton1Click:Connect(function()
	local idx = table.find(amounts, CFG.HatchAmount) or 1
	CFG.HatchAmount = amounts[(idx % #amounts) + 1]
	syncMult()
end)

addToggle("ANTI-AFK", function() return CFG.AntiAfk end, function(v) CFG.AntiAfk = v end)

local statLbl = Instance.new("TextLabel")
statLbl.Size = UDim2.new(1, -4, 0, 56)
statLbl.BackgroundColor3 = Color3.fromRGB(24, 28, 38)
statLbl.TextColor3 = Color3.fromRGB(220, 228, 242)
statLbl.TextSize = 10
statLbl.Font = Enum.Font.Gotham
statLbl.Parent = body
Instance.new("UICorner", statLbl).CornerRadius = UDim.new(0, 8)

task.spawn(function()
	while true do
		statLbl.Text = string.format(
			"Scythe: %s (R:%d | x%.1f)\nHarvested: %d | Planted: %d | Potato: %s\nSold: %d | Egg Ticks: %d",
			tostring(state.detectedScythe),
			tonumber(state.scytheRadius) or 8,
			tonumber(state.scytheMult) or 1,
			state.stats.harvested,
			state.stats.planted,
			tostring(state.bestPotatoId),
			state.stats.sold,
			state.stats.hatched
		)
		task.wait(0.35)
	end
end)

print("[POTATO EMPIRE] Scythe-scaled hub loaded.")
