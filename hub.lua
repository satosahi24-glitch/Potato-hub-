local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreGui = game:GetService("CoreGui")
local VirtualUser = game:GetService("VirtualUser")

local plr = Players.LocalPlayer
local pgui = plr:WaitForChild("PlayerGui")
local uid = plr.UserId

getgenv().PEExactConfig = getgenv().PEExactConfig or {
	AutoHarvest = false,
	AnyRangeHarvest = true,
	AutoTillPlant = false,
	AutoReplaceBestPotato = false,
	AutoSell = false,
	AutoHatch = false,
	AutoSkipHatch = true,
	EggType = "Royal",
	HatchAmount = 1,
	HatchDelay = 0.12,
	BaseBatch = 80,
	AntiAfk = true,
}
local CFG = getgenv().PEExactConfig

local st = getgenv().__PEExactState or {
	loopToken = 0,
	bestPotato = "Potato",
	scythe = "None (1x1)",
	radius = 8,
	mult = 1,
	stats = {
		harvested = 0,
		planted = 0,
		sold = 0,
		hatched = 0,
	},
}
getgenv().__PEExactState = st
st.loopToken = (st.loopToken or 0) + 1
local myToken = st.loopToken

local function rem(name)
	return ReplicatedStorage:FindFirstChild(name, true)
end

local function clickBtn(btn)
	if not btn or not btn:IsA("GuiButton") then
		return false
	end
	local fired = false
	if type(getconnections) == "function" then
		for _, conn in ipairs(getconnections(btn.Activated)) do
			pcall(function()
				conn:Fire()
			end)
			fired = true
		end
		for _, conn in ipairs(getconnections(btn.MouseButton1Click)) do
			pcall(function()
				conn:Fire()
			end)
			fired = true
		end
	end
	return fired
end

local function parseNum(str)
	local clean = (str or ""):gsub(",", "")
	local num, suf = clean:match("%$?([%d%.]+)%s*([KMBT]?)")
	local val = tonumber(num)
	if not val then
		return 0
	end
	local mults = { K = 1e3, M = 1e6, B = 1e9, T = 1e12 }
	return val * (mults[suf] or 1)
end

local TIERS = {
	{ k = "GOD", r = 85, m = 6, l = "God Scythe" },
	{ k = "GALAXY", r = 70, m = 5, l = "Galaxy Scythe" },
	{ k = "VOID", r = 65, m = 5, l = "Void Scythe" },
	{ k = "SOLAR", r = 60, m = 4, l = "Solar Scythe" },
	{ k = "RUBY", r = 50, m = 4, l = "Ruby Scythe" },
	{ k = "EMERALD", r = 45, m = 3.5, l = "Emerald Scythe" },
	{ k = "DIAMOND", r = 40, m = 3, l = "Diamond Scythe" },
	{ k = "GOLDEN", r = 32, m = 2.5, l = "Golden Scythe" },
	{ k = "GOLD", r = 32, m = 2.5, l = "Gold Scythe" },
	{ k = "IRON", r = 22, m = 2, l = "Iron Scythe" },
	{ k = "STEEL", r = 24, m = 2, l = "Steel Scythe" },
	{ k = "STONE", r = 16, m = 1.5, l = "Stone Scythe" },
	{ k = "WOOD", r = 12, m = 1.25, l = "Wooden Scythe" },
}

local function scanScythe()
	local src = {}
	local containers = { plr.Character, plr:FindFirstChild("Backpack") }
	for _, cont in ipairs(containers) do
		if cont then
			for _, item in ipairs(cont:GetChildren()) do
				if item:IsA("Tool") or item:IsA("Model") or item:IsA("Folder") then
					table.insert(src, item.Name)
				end
			end
			for attrName, attrVal in pairs(cont:GetAttributes()) do
				if tostring(attrName):upper():find("SCYTHE", 1, true) then
					table.insert(src, tostring(attrVal))
				end
			end
		end
	end
	for attrName, attrVal in pairs(plr:GetAttributes()) do
		if tostring(attrName):upper():find("SCYTHE", 1, true) then
			table.insert(src, tostring(attrVal))
		end
	end
	local joined = table.concat(src, " "):upper()
	for _, tier in ipairs(TIERS) do
		if joined:find(tier.k, 1, true) then
			st.scythe, st.radius, st.mult = tier.l, tier.r, tier.m
			return
		end
	end
	if joined:find("SCYTHE", 1, true) then
		st.scythe, st.radius, st.mult = "Scythe", 18, 1.5
		return
	end
	st.scythe, st.radius, st.mult = "None (1x1)", 8, 1
end

local function cropPos(crop)
	if crop:IsA("BasePart") then
		return crop.Position
	end
	if crop:IsA("Model") then
		return crop:GetPivot().Position
	end
	local part = crop:FindFirstChildWhichIsA("BasePart", true)
	return part and part.Position or nil
end

local function readyCrop(crop)
	local ready = crop:GetAttribute("Ready")
	if ready == true then
		return true
	end
	local stage = crop:GetAttribute("Stage")
	if type(stage) == "number" and stage >= 2 then
		return true
	end
	return false
end

local function doHarvest()
	if not CFG.AutoHarvest then
		return
	end
	local hEv = rem("HarvestCrop")
	local fEv = rem("PotatoHarvestFlight")
	local crops = workspace:FindFirstChild("Crops")
	if not hEv or not hEv:IsA("RemoteEvent") or not crops then
		return
	end
	scanScythe()
	local maxB = math.floor((CFG.BaseBatch or 80) * (st.mult or 1))
	local ch = plr.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	local orig = hrp and hrp.Position or nil
	local list = {}
	for _, crop in ipairs(crops:GetChildren()) do
		local own = crop:GetAttribute("Owner") or crop:GetAttribute("OwnerUserId")
		if (own == uid or tostring(own) == tostring(uid)) and readyCrop(crop) then
			local pos = cropPos(crop)
			local dist = (orig and pos) and (pos - orig).Magnitude or 0
			if CFG.AnyRangeHarvest or not orig or dist <= st.radius then
				table.insert(list, { c = crop, pos = pos, d = dist })
			end
		end
	end
	table.sort(list, function(a, b)
		return a.d < b.d
	end)
	local seen, cnt = {}, 0
	for _, entry in ipairs(list) do
		if not CFG.AutoHarvest or cnt >= maxB then
			break
		end
		if not seen[entry.c] then
			local cluster = { entry }
			if entry.pos then
				for _, other in ipairs(list) do
					if other.c ~= entry.c and not seen[other.c] and other.pos and (other.pos - entry.pos).Magnitude <= st.radius then
						table.insert(cluster, other)
					end
				end
			end
			for _, item in ipairs(cluster) do
				if not CFG.AutoHarvest or cnt >= maxB then
					break
				end
				if not seen[item.c] then
					seen[item.c] = true
					pcall(function()
						hEv:FireServer(item.c)
					end)
					if fEv and fEv:IsA("RemoteEvent") then
						pcall(function()
							fEv:FireServer(item.c)
						end)
					end
					cnt += 1
				end
			end
		end
	end
	if cnt > 0 then
		st.stats.harvested += cnt
	end
end

local function pickBestPotato()
	local bestP, bestOff, bestN = -1, nil, st.bestPotato
	local shop = pgui:FindFirstChild("ShopUI")
	local cat = shop and shop:FindFirstChild("Catalog", true)
	if cat then
		for _, off in ipairs(cat:GetChildren()) do
			if off.Name:match("^Offer_") then
				local txt, pr = "", 0
				for _, lbl in ipairs(off:GetDescendants()) do
					if lbl:IsA("TextLabel") then
						txt = txt .. " " .. lbl.Text
						local p = parseNum(lbl.Text)
						if p > pr then
							pr = p
						end
					end
				end
				local u = txt:upper()
				if (u:find("POTATO", 1, true) or u:find("GROW", 1, true)) and not u:find("EGG", 1, true) and not u:find("SCYTHE", 1, true) then
					if not (u:find("LOCK", 1, true) or u:find("REBIRTH", 1, true)) and pr >= bestP then
						bestP, bestOff, bestN = pr, off, off.Name:gsub("^Offer_", "")
					end
				end
			end
		end
	end
	if bestOff then
		local buyBtn = bestOff:FindFirstChild("Purchase", true)
		if buyBtn and buyBtn:IsA("GuiButton") then
			clickBtn(buyBtn)
		end
		local pf = rem("PurchaseItem")
		if pf and pf:IsA("RemoteFunction") then
			pcall(function()
				pf:InvokeServer(bestN)
			end)
			pcall(function()
				pf:InvokeServer("Seeds", bestN)
			end)
		end
		st.bestPotato = bestN
	end
	local hb = pgui:FindFirstChild("HotbarOnly") and pgui.HotbarOnly:FindFirstChild("Hotbar")
	if hb then
		local bestB, bestS = nil, -1
		for _, slot in ipairs(hb:GetChildren()) do
			if slot:IsA("GuiButton") then
				local sTxt = ""
				for _, lbl in ipairs(slot:GetDescendants()) do
					if lbl:IsA("TextLabel") then
						sTxt = sTxt .. " " .. lbl.Text
					end
				end
				local u = sTxt:upper()
				if u:find("POTATO", 1, true) then
					local sc = (u:find("GOD", 1, true) and 500)
						or (u:find("GALAXY", 1, true) and 400)
						or (u:find("PHOENIX", 1, true) and 300)
						or (u:find("GOLDEN", 1, true) and 200)
						or 100
					if sc >= bestS then
						bestS, bestB = sc, slot
					end
				end
			end
		end
		if bestB then
			clickBtn(bestB)
		end
	end
end

local function doTillPlant()
	if CFG.AutoReplaceBestPotato then
		pickBestPotato()
	end
	local tiles = workspace:FindFirstChild("FarmTiles")
	if not tiles then
		return
	end
	local tEv, pEv, rEv = rem("TillTile"), rem("PlantSeed"), rem("ReplaceCrop")
	local cnt, maxB = 0, math.floor((CFG.BaseBatch or 80) * (st.mult or 1))
	for _, strip in ipairs(tiles:GetChildren()) do
		if cnt >= maxB then
			break
		end
		for _, tile in ipairs(strip:GetChildren()) do
			if cnt >= maxB then
				break
			end
			local own = tile:GetAttribute("OwnerUserId") or tile:GetAttribute("Owner")
			if own == uid or tostring(own) == tostring(uid) then
				local ti, pl = tile:GetAttribute("Tilled"), tile:GetAttribute("Planted")
				if ti == false and tEv and tEv:IsA("RemoteEvent") then
					pcall(function()
						tEv:FireServer(tile)
					end)
					cnt += 1
				elseif pl == false and pEv and pEv:IsA("RemoteEvent") then
					pcall(function()
						pEv:FireServer(tile, st.bestPotato)
						pEv:FireServer(tile)
					end)
					cnt += 1
				elseif CFG.AutoReplaceBestPotato and rEv and rEv:IsA("RemoteEvent") then
					pcall(function()
						rEv:FireServer(tile, st.bestPotato)
					end)
				end
			end
		end
	end
	if cnt > 0 then
		st.stats.planted += cnt
	end
end

local function doSell()
	if not CFG.AutoSell then
		return
	end
	local sold = false

	local shop = pgui:FindFirstChild("ShopUI")
	local sellBody = shop and shop:FindFirstChild("Sell", true) and shop:FindFirstChild("Sell", true):FindFirstChild("Body")
	if sellBody then
		local confirmAll = sellBody:FindFirstChild("SellAll", true)
		local sellBtn = sellBody:FindFirstChild("SellButton", true)
		if confirmAll and confirmAll:IsA("GuiButton") and clickBtn(confirmAll) then
			sold = true
		elseif sellBtn and sellBtn:IsA("GuiButton") and clickBtn(sellBtn) then
			sold = true
		end
	end

	local sellStand = workspace:FindFirstChild("Shops") and workspace.Shops:FindFirstChild("SellStand")
	if sellStand and type(fireproximityprompt) == "function" then
		for _, desc in ipairs(sellStand:GetDescendants()) do
			if desc:IsA("ProximityPrompt") then
				pcall(function()
					fireproximityprompt(desc)
				end)
				sold = true
			end
		end
	end

	local sEv = rem("SellAll")
	if sEv and sEv:IsA("RemoteEvent") then
		pcall(function()
			sEv:FireServer()
		end)
		sold = true
	end

	local sFn = rem("SellItem")
	if sFn and sFn:IsA("RemoteFunction") then
		pcall(function()
			sFn:InvokeServer("All")
		end)
		sold = true
	end

	if sold then
		st.stats.sold += 1
	end
end

local function skipHatch()
	if not CFG.AutoSkipHatch or not CFG.AutoHatch then
		return
	end
	local sc = pgui:FindFirstChild("EggHatchScene")
	if sc then
		local tap = sc:FindFirstChild("TapAnywhere", true)
		if tap and CFG.AutoHatch then
			for _ = 1, 3 do
				if not CFG.AutoHatch then
					break
				end
				clickBtn(tap)
			end
		end
		local aw = sc:FindFirstChild("Awesome", true)
		if aw and CFG.AutoHatch then
			clickBtn(aw)
		end
	end
end

local function getEggChoiceList()
	local list = { "Farm", "Golden", "Royal" }
	local seen = { FARM = true, GOLDEN = true, ROYAL = true }
	local shop = pgui:FindFirstChild("ShopUI")
	local cat = shop and shop:FindFirstChild("Catalog", true)
	if cat then
		for _, off in ipairs(cat:GetChildren()) do
			local txt = ""
			for _, lbl in ipairs(off:GetDescendants()) do
				if lbl:IsA("TextLabel") then
					txt = txt .. " " .. lbl.Text
				end
			end
			local eggName = txt:match("([%a%s]-Egg)")
			if eggName then
				local short = eggName:gsub("%s*Egg$", ""):match("^%s*(.-)%s*$")
				if short and #short > 0 then
					local key = short:upper()
					if not seen[key] then
						seen[key] = true
						table.insert(list, short)
					end
				end
			end
		end
	end
	return list
end

local function doHatch()
	if not CFG.AutoHatch then
		return
	end
	skipHatch()
	if not CFG.AutoHatch then
		return
	end

	local mult = tonumber(CFG.HatchAmount) or 1
	local targetEgg = tostring(CFG.EggType or "Royal")
	local targetUpper = targetEgg:upper()
	local did = false

	local shop = pgui:FindFirstChild("ShopUI")
	local cat = shop and shop:FindFirstChild("Catalog", true)
	if cat then
		for _, off in ipairs(cat:GetChildren()) do
			if not CFG.AutoHatch then
				break
			end
			local cardText = ""
			for _, lbl in ipairs(off:GetDescendants()) do
				if lbl:IsA("TextLabel") then
					cardText = cardText .. " " .. lbl.Text
				end
			end
			if cardText:upper():find(targetUpper, 1, true) then
				local multBtn = nil
				for _, btn in ipairs(off:GetDescendants()) do
					if btn:IsA("GuiButton") then
						local bTxt = (btn.Text or ""):upper():gsub("%s+", "")
						if bTxt == tostring(mult) .. "X" then
							multBtn = btn
						end
					end
				end
				if multBtn then
					clickBtn(multBtn)
				end
				for _, btn in ipairs(off:GetDescendants()) do
					if btn:IsA("GuiButton") and btn ~= multBtn then
						local bTxt = (btn.Text or ""):upper()
						if not bTxt:find("PETS", 1, true) and not bTxt:find("CHANCES", 1, true) then
							if clickBtn(btn) then
								did = true
							end
						end
					end
				end
				if did then
					break
				end
			end
		end
	end

	if CFG.AutoHatch then
		local pf, sf = rem("PurchaseItem"), rem("ShopRequest")
		local eid = targetEgg .. "Egg"
		if pf and pf:IsA("RemoteFunction") then
			pcall(function()
				pf:InvokeServer(eid, mult)
			end)
			pcall(function()
				pf:InvokeServer("Eggs", eid, mult)
			end)
			did = true
		end
		if sf and sf:IsA("RemoteFunction") then
			pcall(function()
				sf:InvokeServer("Purchase", eid, mult)
			end)
			did = true
		end
	end

	if CFG.AutoHatch then
		skipHatch()
	end

	if did and CFG.AutoHatch then
		st.stats.hatched += 1
	end
end

task.spawn(function()
	while st.loopToken == myToken do
		scanScythe()
		if CFG.AutoHarvest then
			doHarvest()
		end
		if CFG.AutoTillPlant or CFG.AutoReplaceBestPotato then
			doTillPlant()
		end
		task.wait(0.2)
	end
end)

task.spawn(function()
	while st.loopToken == myToken do
		if CFG.AutoSell then
			doSell()
		end
		task.wait(0.85)
	end
end)

task.spawn(function()
	while st.loopToken == myToken do
		if CFG.AutoHatch then
			doHatch()
			local delayStep = math.clamp(tonumber(CFG.HatchDelay) or 0.12, 0.08, 1.5)
			local elapsed = 0
			while elapsed < delayStep and CFG.AutoHatch and st.loopToken == myToken do
				local dt = task.wait(0.05)
				elapsed += dt
			end
		else
			task.wait(0.15)
		end
	end
end)

task.spawn(function()
	while st.loopToken == myToken do
		task.wait(180)
		if CFG.AntiAfk and st.loopToken == myToken then
			pcall(function()
				VirtualUser:CaptureController()
				VirtualUser:ClickButton2(Vector2.new())
			end)
		end
	end
end)

local oldG = CoreGui:FindFirstChild("PotatoEmpireExactHub")
if oldG then
	oldG:Destroy()
end
local gui = Instance.new("ScreenGui")
gui.Name = "PotatoEmpireExactHub"
gui.ResetOnSpawn = false
pcall(function()
	gui.Parent = CoreGui
end)
if not gui.Parent then
	gui.Parent = pgui
end

local pill = Instance.new("TextButton")
pill.Size = UDim2.fromOffset(154, 36)
pill.Position = UDim2.new(1, -170, 0.14, 0)
pill.BackgroundColor3 = Color3.fromRGB(24, 28, 38)
pill.Text = "POTATO HUB [OPEN]"
pill.TextColor3 = Color3.fromRGB(245, 248, 255)
pill.TextSize = 11
pill.Font = Enum.Font.GothamBold
pill.Active = true
pill.Draggable = true
pill.Visible = false
pill.Parent = gui
Instance.new("UICorner", pill).CornerRadius = UDim.new(0, 18)

local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(386, 425)
main.Position = UDim2.new(0.5, -193, 0.5, -212)
main.BackgroundColor3 = Color3.fromRGB(16, 18, 24)
main.BorderSizePixel = 0
main.Active = true
main.Draggable = true
main.Parent = gui
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 14)

local top = Instance.new("Frame")
top.Size = UDim2.new(1, 0, 0, 36)
top.BackgroundColor3 = Color3.fromRGB(24, 28, 38)
top.BorderSizePixel = 0
top.Parent = main
Instance.new("UICorner", top).CornerRadius = UDim.new(0, 14)

local tLbl = Instance.new("TextLabel")
tLbl.Size = UDim2.new(1, -92, 1, 0)
tLbl.Position = UDim2.fromOffset(12, 0)
tLbl.BackgroundTransparency = 1
tLbl.Text = "POTATO EMPIRE | SCYTHE HUB"
tLbl.TextColor3 = Color3.fromRGB(245, 248, 255)
tLbl.TextSize = 12
tLbl.Font = Enum.Font.GothamBold
tLbl.TextXAlignment = Enum.TextXAlignment.Left
tLbl.Parent = top

local mBtn = Instance.new("TextButton")
mBtn.Size = UDim2.fromOffset(70, 24)
mBtn.Position = UDim2.new(1, -78, 0, 6)
mBtn.BackgroundColor3 = Color3.fromRGB(45, 52, 68)
mBtn.Text = "MINIMIZE"
mBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
mBtn.TextSize = 10
mBtn.Font = Enum.Font.GothamBold
mBtn.Parent = top
Instance.new("UICorner", mBtn).CornerRadius = UDim.new(0, 8)
mBtn.MouseButton1Click:Connect(function()
	main.Visible = false
	pill.Visible = true
end)
pill.MouseButton1Click:Connect(function()
	pill.Visible = false
	main.Visible = true
end)

local body = Instance.new("ScrollingFrame")
body.Size = UDim2.new(1, -14, 1, -44)
body.Position = UDim2.fromOffset(7, 40)
body.BackgroundTransparency = 1
body.BorderSizePixel = 0
body.ScrollBarThickness = 4
body.CanvasSize = UDim2.new(0, 0, 0, 0)
body.AutomaticCanvasSize = Enum.AutomaticSize.Y
body.Parent = main

local lay = Instance.new("UIListLayout")
lay.Padding = UDim.new(0, 6)
lay.SortOrder = Enum.SortOrder.LayoutOrder
lay.Parent = body

local function addTog(lbl, get, set)
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, -4, 0, 31)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 11
	b.TextColor3 = Color3.fromRGB(255, 255, 255)
	b.Parent = body
	Instance.new("UICorner", b).CornerRadius = UDim.new(0, 8)
	local function sync()
		local on = get()
		b.Text = string.format("%s: %s", lbl, on and "ON" or "OFF")
		b.BackgroundColor3 = on and Color3.fromRGB(32, 132, 78) or Color3.fromRGB(44, 48, 60)
	end
	sync()
	b.MouseButton1Click:Connect(function()
		set(not get())
		sync()
	end)
end

addTog("AUTO HARVEST", function()
	return CFG.AutoHarvest
end, function(v)
	CFG.AutoHarvest = v
end)
addTog("ANY-RANGE HARVEST", function()
	return CFG.AnyRangeHarvest
end, function(v)
	CFG.AnyRangeHarvest = v
end)
addTog("AUTO TILL + PLANT", function()
	return CFG.AutoTillPlant
end, function(v)
	CFG.AutoTillPlant = v
end)
addTog("AUTO BUY & REPLACE POTATO", function()
	return CFG.AutoReplaceBestPotato
end, function(v)
	CFG.AutoReplaceBestPotato = v
end)
addTog("AUTO SELL", function()
	return CFG.AutoSell
end, function(v)
	CFG.AutoSell = v
end)
addTog("AUTO OPEN EGGS", function()
	return CFG.AutoHatch
end, function(v)
	CFG.AutoHatch = v
end)
addTog("AUTO SKIP EGG POPUP", function()
	return CFG.AutoSkipHatch
end, function(v)
	CFG.AutoSkipHatch = v
end)

local eggBtn = Instance.new("TextButton")
eggBtn.Size = UDim2.new(1, -4, 0, 31)
eggBtn.BackgroundColor3 = Color3.fromRGB(98, 56, 138)
eggBtn.Font = Enum.Font.GothamBold
eggBtn.TextSize = 11
eggBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
eggBtn.Parent = body
Instance.new("UICorner", eggBtn).CornerRadius = UDim.new(0, 8)
local function syncEgg()
	eggBtn.Text = string.format("EGG TYPE: %s Egg", tostring(CFG.EggType or "Royal"))
end
syncEgg()
eggBtn.MouseButton1Click:Connect(function()
	local choices = getEggChoiceList()
	local curIdx = 1
	for i, name in ipairs(choices) do
		if name:upper() == tostring(CFG.EggType or "Royal"):upper() then
			curIdx = i
			break
		end
	end
	CFG.EggType = choices[(curIdx % #choices) + 1]
	syncEgg()
end)

local mMult = Instance.new("TextButton")
mMult.Size = UDim2.new(1, -4, 0, 31)
mMult.BackgroundColor3 = Color3.fromRGB(52, 74, 132)
mMult.Font = Enum.Font.GothamBold
mMult.TextSize = 11
mMult.TextColor3 = Color3.fromRGB(255, 255, 255)
mMult.Parent = body
Instance.new("UICorner", mMult).CornerRadius = UDim.new(0, 8)
local amts = { 1, 3, 10, 100 }
local function syncM()
	mMult.Text = string.format("EGG COUNT: %dX (%.2fs)", CFG.HatchAmount or 1, CFG.HatchDelay or 0.12)
end
syncM()
mMult.MouseButton1Click:Connect(function()
	local i = table.find(amts, CFG.HatchAmount) or 1
	CFG.HatchAmount = amts[(i % #amts) + 1]
	syncM()
end)

addTog("ANTI-AFK", function()
	return CFG.AntiAfk
end, function(v)
	CFG.AntiAfk = v
end)

local sLbl = Instance.new("TextLabel")
sLbl.Size = UDim2.new(1, -4, 0, 56)
sLbl.BackgroundColor3 = Color3.fromRGB(24, 28, 38)
sLbl.TextColor3 = Color3.fromRGB(220, 228, 242)
sLbl.TextSize = 10
sLbl.Font = Enum.Font.Gotham
sLbl.Parent = body
Instance.new("UICorner", sLbl).CornerRadius = UDim.new(0, 8)

task.spawn(function()
	while st.loopToken == myToken do
		sLbl.Text = string.format(
			"Scythe: %s (R:%d | x%.1f) | Egg: %s\nHarvested: %d | Planted: %d | Potato: %s\nSold: %d | Egg Ticks: %d",
			tostring(st.scythe),
			tonumber(st.radius) or 8,
			tonumber(st.mult) or 1,
			tostring(CFG.EggType or "Royal"),
			st.stats.harvested,
			st.stats.planted,
			tostring(st.bestPotato),
			st.stats.sold,
			st.stats.hatched
		)
		task.wait(0.35)
	end
end)

print("[POTATO EMPIRE] Sell, egg picker & loop-stop hub loaded.")
