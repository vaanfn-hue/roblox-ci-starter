--!strict
-- ShopService: las tiendas de monedas de la plaza (puestos de Pociones y Cristales). Las reglas están en
-- Shop (lógica pura, con tests); aquí se cobra, se guarda (en progress.shop, con el resto de datos del
-- jugador) y se aplican los efectos. El cliente solo pide: todo lo decide el servidor.
-- Efectos que publica como atributos del jugador (los leen otros sistemas):
--   PotionMultiplier (x2 monedas) → PlayerDataService.incomePerSecond
--   PotionLuck (suerte) → apertura de huevos · PotionSpeed y PotionJump → poderes en Torres del Caos
--   BlockSkin (aspecto de los bloques) → TowerItems · Potions (JSON, segundos que quedan) → la interfaz

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = require(ReplicatedStorage.Shared.Economy)
local Shop = require(ReplicatedStorage.Shared.Shop)
local Analytics = require(script.Parent.Analytics)
local PlayerDataService = require(script.Parent.PlayerDataService)
local RateLimit = require(script.Parent.RateLimit)

local ShopService = {}

local TRAIL_NAME = "ShopTrail"
local EXPIRE_CHECK_SECONDS = 2

export type Options = {
	remote: RemoteFunction,
	notify: (player: Player, message: string) -> (),
}

local limiter = RateLimit.new(6, 3)

local function stateOf(player: Player): (any, Shop.State?)
	local profile = PlayerDataService.get(player)
	if profile == nil then
		return nil, nil
	end
	local progress = profile.data.progress
	local state = Shop.sanitize(progress.shop, os.time())
	progress.shop = state
	return profile, state
end

local function rgb(values: { number }?): Color3
	local v = values or { 255, 255, 255 }
	return Color3.fromRGB(v[1], v[2], v[3])
end

-- Rastro detrás del personaje (se replica a todos): un Trail entre dos attachments de la HumanoidRootPart.
local function applyTrail(player: Player, state: Shop.State)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	if root == nil then
		return
	end
	for _, name in { TRAIL_NAME, `{TRAIL_NAME}Top`, `{TRAIL_NAME}Bottom` } do
		local old = root:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
	local item = Shop.item(state.trail)
	if item == nil then
		return
	end
	local top = Instance.new("Attachment")
	top.Name = `{TRAIL_NAME}Top`
	top.Position = Vector3.new(0, 0.9, 0)
	top.Parent = root
	local bottom = Instance.new("Attachment")
	bottom.Name = `{TRAIL_NAME}Bottom`
	bottom.Position = Vector3.new(0, -0.9, 0)
	bottom.Parent = root
	local trail = Instance.new("Trail")
	trail.Name = TRAIL_NAME
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Color = ColorSequence.new(rgb(item.color), rgb(item.color2))
	trail.Transparency = NumberSequence.new(0.15, 1)
	trail.Lifetime = 0.6
	trail.LightEmission = 1
	trail.FaceCamera = true
	trail.Parent = root
end

-- Publica los efectos activos como atributos (y el rastro).
local function publish(player: Player, state: Shop.State)
	local now = os.time()
	player:SetAttribute("PotionMultiplier", Shop.coinMultiplier(state, now))
	player:SetAttribute("PotionLuck", Shop.hasEffect(state, "luck", now))
	player:SetAttribute("PotionSpeed", Shop.speedBonus(state, now))
	player:SetAttribute("PotionJump", Shop.jumpBonus(state, now))
	player:SetAttribute("BlockSkin", state.skin)
	local left = {}
	for id in state.potions do
		left[id] = Shop.secondsLeft(state, id, now)
	end
	player:SetAttribute("Potions", HttpService:JSONEncode(left))
	applyTrail(player, state)
end

-- Ingresos para el precio: los de siempre, sin la poción de monedas (si no, encarecería las compras).
local function incomeForPrice(player: Player): number
	local income = PlayerDataService.incomePerSecond(player) or 0
	return income / PlayerDataService.potionMultiplier(player)
end

local function info(player: Player, ok: boolean, reason: string?): { [string]: any }
	local profile, state = stateOf(player)
	if profile == nil or state == nil then
		return { ok = false, reason = "datos", items = {} }
	end
	local income = incomeForPrice(player)
	local now = os.time()
	local deal = Shop.dailyDeal(now)
	local items = {}
	for _, item in Shop.ITEMS do
		table.insert(items, {
			id = item.id,
			price = Shop.price(item, income, item.id == deal),
			fullPrice = Shop.price(item, income),
			owned = state.owned[item.id] == true,
			equipped = state.skin == item.id or state.trail == item.id,
			secondsLeft = Shop.secondsLeft(state, item.id, now),
		})
	end
	return {
		ok = ok,
		reason = reason,
		items = items,
		coins = profile.data.wallet.coins,
		deal = deal,
		dealEndsIn = Shop.SECONDS_PER_DAY - now % Shop.SECONDS_PER_DAY,
	}
end

local function buy(player: Player, id: any, options: Options): (boolean, string?)
	local item = Shop.item(id)
	local profile, state = stateOf(player)
	if item == nil or profile == nil or state == nil then
		return false, "objeto"
	end
	local nextState, reason = Shop.buy(state, item.id, os.time())
	if nextState == nil then
		return false, reason
	end
	local now = os.time()
	local price = Shop.price(item, incomeForPrice(player), item.id == Shop.dailyDeal(now))
	local nextWallet = Economy.buy(profile.data.wallet, price)
	if nextWallet == nil then
		return false, "dinero"
	end
	profile.data.wallet = nextWallet
	profile.data.progress.shop = nextState
	PlayerDataService.refreshLeaderstats(player, nextWallet)
	Analytics.spent(player, price, nextWallet.coins, "Shop", `Shop_{item.id}`)
	publish(player, nextState)
	if item.effect then
		options.notify(player, `{item.icon} ¡{item.name} activada! ({item.description})`)
	else
		options.notify(player, `{item.icon} ¡Tienes {item.name}! Ya lo llevas puesto`)
	end
	return true, nil
end

-- Entrega un objeto sin cobrarlo (premios del pase de temporada).
function ShopService.grant(player: Player, id: string): (boolean, string?)
	local profile, state = stateOf(player)
	if profile == nil or state == nil then
		return false, "datos"
	end
	local nextState, reason = Shop.grant(state, id, os.time())
	if nextState == nil then
		return false, reason
	end
	profile.data.progress.shop = nextState
	publish(player, nextState)
	return true, nil
end

local function equip(player: Player, id: any, slot: any): (boolean, string?)
	local profile, state = stateOf(player)
	if profile == nil or state == nil then
		return false, "datos"
	end
	local nextState, reason
	if id == nil then
		nextState, reason = Shop.equip(state, nil, if type(slot) == "string" then slot else nil)
	elseif type(id) == "string" then
		nextState, reason = Shop.equip(state, id)
	end
	if nextState == nil then
		return false, reason or "objeto"
	end
	profile.data.progress.shop = nextState
	publish(player, nextState)
	return true, nil
end

-- Al cargar los datos del jugador: repara lo guardado y aplica sus efectos.
function ShopService.load(player: Player)
	local _, state = stateOf(player)
	if state then
		publish(player, state)
	end
	player.CharacterAdded:Connect(function()
		task.wait(0.2)
		local _, current = stateOf(player)
		if current then
			applyTrail(player, current)
		end
	end)
end

function ShopService.start(options: Options)
	options.remote.OnServerInvoke = function(player: Player, action: any, id: any, slot: any)
		if not limiter:allow(player.UserId, os.clock()) then
			return info(player, false, "rapido")
		end
		if action == "buy" then
			local ok, reason = buy(player, id, options)
			return info(player, ok, reason)
		elseif action == "equip" then
			local ok, reason = equip(player, id, slot)
			return info(player, ok, reason)
		end
		return info(player, true, nil)
	end

	Players.PlayerRemoving:Connect(function(player)
		limiter:forget(player.UserId)
	end)

	-- Las pociones se acaban aunque no pase nada más: se revisa cada poco.
	task.spawn(function()
		while true do
			task.wait(EXPIRE_CHECK_SECONDS)
			for _, player in Players:GetPlayers() do
				local profile, state = stateOf(player)
				if profile and state then
					local nextState, ended = Shop.expire(state, os.time())
					if #ended > 0 then
						profile.data.progress.shop = nextState
						publish(player, nextState)
						for _, id in ended do
							local item = Shop.item(id)
							if item then
								options.notify(player, `{item.icon} Se ha acabado tu {item.name}`)
							end
						end
					end
				end
			end
		end
	end)
end

return ShopService
