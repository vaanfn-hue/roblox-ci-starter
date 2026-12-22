--!strict
-- SocialService: logros, títulos, temporada semanal y bonus de amigos en el servidor.
--   · Logros: cada CHECK_SECONDS se comparan los datos reales del jugador con Social.ACHIEVEMENTS; el
--     logro se apunta ANTES de pagar el premio, así nunca se paga dos veces. Se guarda en progress.social.
--   · Título: el jugador elige uno de sus logros (remoto SetTitle, validado) y se ve sobre su cabeza
--     para todos (BillboardGui en el personaje, creado por el servidor).
--   · Temporada: un OrderedDataStore por semana ("TowerWeek_<semana>", clave User_<UserId> como
--     PlayerData, para el borrado RTBF). Tablón en el hub con el top 10 de la semana. Al entrar, si el
--     jugador quedó en el top 10 la semana anterior, cobra su premio una vez.
--   · Amigos: atributo FriendBonus (x1.1 por amigo en el servidor, hasta x1.3) que suma a los ingresos.
-- Sin DataStore (Studio sin acceso a la API) todo funciona menos el ranking semanal.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local LobbyLayout = require(ReplicatedStorage.Shared.LobbyLayout)
local Pets = require(ReplicatedStorage.Shared.Pets)
local Social = require(ReplicatedStorage.Shared.Social)
local Format = require(ReplicatedStorage.Shared.Format)
local PlayerDataService = require(script.Parent.PlayerDataService)
local RateLimit = require(script.Parent.RateLimit)

local SocialService = {}

local CHECK_SECONDS = 2
local BOARD_REFRESH_SECONDS = 60
-- Al norte de la plaza, al final del puente dorado, mirando al spawn.
local BOARD_POSITION = CFrame.new(LobbyLayout.SEASON_BOARD) * CFrame.Angles(0, math.pi, 0)

export type Options = {
	notify: (player: Player, message: string) -> (),
	setTitleRemote: RemoteEvent,
}

local notify: (player: Player, message: string) -> () = function(_player, _message) end
local titleLimiter = RateLimit.new(4, 1)
local loaded: { [Player]: boolean } = {}

-- ===== Estado =====

local function stateOf(player: Player): Social.State?
	local profile = PlayerDataService.get(player)
	local progress = profile and profile.data.progress
	return if progress then progress.social else nil
end

local function snapshot(player: Player): Social.Snapshot?
	local profile = PlayerDataService.get(player)
	if profile == nil or profile.data.progress == nil then
		return nil
	end
	local data = profile.data
	local progress = data.progress
	local pets = data.pets
	local bestTier = 0
	if type(pets) == "table" and type(pets.owned) == "table" then
		for _, pet in pets.owned do
			local kind = Pets.kind(pet.kind)
			if kind and kind.egg ~= "premium" then -- los logros no se compran
				bestTier = math.max(bestTier, Pets.rarityTier(kind))
			end
		end
	end
	local eggTypes = 0
	if type(pets) == "table" and type(pets.owned) == "table" then
		for _, egg in Pets.EGGS do
			if Pets.eggCount(pets :: any, egg.id) > 0 then
				eggTypes += 1
			end
		end
	end
	return {
		wins = progress.tower.wins,
		rounds = progress.tower.rounds,
		bestStreak = progress.tower.bestStreak,
		bestSeconds = progress.tower.bestSeconds,
		rebirths = data.wallet.rebirths,
		hatched = if type(pets) == "table" and type(pets.hatched) == "number" then pets.hatched else 0,
		bestPetTier = bestTier,
		eggTypes = eggTypes,
		dailyStreak = progress.daily.streak,
		seasonsTop = progress.social.seasonsTop,
	}
end

-- Atributos que lee el cliente (panel de logros).
local function publish(player: Player)
	local state = stateOf(player)
	if state == nil then
		return
	end
	player:SetAttribute("Achievements", table.concat(state.achievements, ","))
	player:SetAttribute("Title", state.title or "")
end

-- ===== Título sobre la cabeza =====

local RARITY_COLORS = {
	comun = Color3.fromRGB(150, 215, 255),
	raro = Color3.fromRGB(70, 160, 255),
	epico = Color3.fromRGB(196, 110, 255),
	legendario = Color3.fromRGB(255, 186, 50),
}

-- El cartel va en el personaje (no en la cabeza) y apunta a la cabeza: al cargar el avatar Roblox
-- puede cambiar la cabeza por otra, y un cartel dentro de ella desaparecería.
local function applyTitle(player: Player)
	local character = player.Character
	local head = character and character:FindFirstChild("Head") :: BasePart?
	if character == nil or head == nil then
		return
	end
	local existing = character:FindFirstChild("TitleTag")
	if existing then
		existing:Destroy()
	end
	local state = stateOf(player)
	local achievement = state and state.title and Social.achievement(state.title)
	local premium = player:GetAttribute("PremiumPass") == true
	if achievement == nil and not premium then
		return
	end
	local tag = Instance.new("BillboardGui")
	tag.Name = "TitleTag"
	tag.Size = UDim2.fromOffset(220, 30)
	tag.StudsOffset = Vector3.new(0, 2.6, 0)
	tag.MaxDistance = 90
	tag.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.FontFace = Font.new("rbxasset://fonts/families/FredokaOne.json")
	local text = if achievement then `{achievement.icon} {achievement.title}` else "Premium"
	label.Text = if premium then `👑 {text}` else text
	label.TextColor3 = if premium
		then Color3.fromRGB(255, 210, 70)
		elseif achievement then RARITY_COLORS[achievement.rarity] or Color3.new(1, 1, 1)
		else Color3.new(1, 1, 1)
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = Color3.fromRGB(10, 6, 18)
	stroke.Parent = label
	label.Parent = tag
	tag.Adornee = head
	tag.Parent = character
end

-- ===== Logros =====

local function checkAchievements(player: Player)
	local state = stateOf(player)
	local s = snapshot(player)
	if state == nil or s == nil then
		return
	end
	local unlocked = Social.newlyUnlocked(state, s)
	if #unlocked == 0 then
		return
	end
	for _, achievement in unlocked do
		-- Primero se apunta: si algo falla después, el premio no se paga dos veces.
		if Social.unlock(state, achievement.id) then
			local income = PlayerDataService.incomePerSecond(player) or 0
			local reward = Social.reward(achievement, income)
			local paid = PlayerDataService.addCoins(player, reward, "Gameplay", "Achievement") or 0
			notify(
				player,
				`🏅 ¡Logro! {achievement.icon} {achievement.name}: +{Format.number(paid)} monedas · título "{achievement.title}" disponible`
			)
		end
	end
	publish(player)
end

-- ===== Temporada semanal =====

local weekStores: { [number]: OrderedDataStore } = {}
local storesDisabled = false
local topCache: { [number]: { { userId: number, wins: number } } } = {}
local names: { [number]: string } = {}

local function weekStore(week: number): OrderedDataStore?
	if storesDisabled then
		return nil
	end
	if weekStores[week] == nil then
		local ok, result = pcall(function()
			return DataStoreService:GetOrderedDataStore(`TowerWeek_{week}`)
		end)
		if not ok then
			storesDisabled = true
			warn(`[SocialService] sin ranking semanal: {result}`)
			return nil
		end
		weekStores[week] = result
	end
	return weekStores[week]
end

-- Top 10 de una semana (nil si no se pudo leer).
local function fetchTop(week: number): { { userId: number, wins: number } }?
	local store = weekStore(week)
	if store == nil then
		return nil
	end
	local ok, pages = pcall(function()
		return store:GetSortedAsync(false, Social.SEASON_TOP)
	end)
	if not ok then
		warn(`[SocialService] no se pudo leer el ranking semanal: {pages}`)
		return nil
	end
	local result = {}
	for _, entry in (pages :: DataStorePages):GetCurrentPage() do
		local userId = tonumber(string.match(entry.key, "^User_(%d+)$"))
		if userId and type(entry.value) == "number" and entry.value > 0 then
			table.insert(result, { userId = userId, wins = entry.value })
		end
	end
	topCache[week] = result
	return result
end

local function nameOf(userId: number): string
	if names[userId] then
		return names[userId]
	end
	local player = Players:GetPlayerByUserId(userId)
	if player then
		names[userId] = player.DisplayName
		return player.DisplayName
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	names[userId] = if ok then name else "?"
	return names[userId]
end

-- Top de la semana actual tal como se leyó la última vez (nil si aún no se ha leído o no hay ranking).
function SocialService.currentTop(): { { userId: number, wins: number } }?
	return topCache[Social.weekIndex(os.time())]
end

SocialService.nameOf = nameOf

-- Una victoria más en la semana actual.
function SocialService.recordWin(player: Player)
	local store = weekStore(Social.weekIndex(os.time()))
	if store == nil then
		return
	end
	local userId = player.UserId
	task.spawn(function()
		local ok, err = pcall(function()
			store:UpdateAsync(`User_{userId}`, function(old)
				return (if type(old) == "number" then old else 0) + 1, { userId }
			end)
		end)
		if not ok then
			warn(`[SocialService] no se pudo apuntar la victoria semanal: {err}`)
		end
	end)
end

-- Premio de la semana anterior, una sola vez.
local function claimSeason(player: Player)
	local state = stateOf(player)
	local lastWeek = Social.weekIndex(os.time()) - 1
	if state == nil or not Social.canClaimSeason(state, lastWeek) then
		return
	end
	local top = topCache[lastWeek] or fetchTop(lastWeek)
	if top == nil or not player.Parent then
		return
	end
	for rank, entry in top do
		if entry.userId == player.UserId then
			local seconds = Social.seasonPrizeSeconds(rank)
			if seconds then
				state = stateOf(player) -- puede haber cambiado mientras se leía
				if state == nil or not Social.canClaimSeason(state, lastWeek) then
					return
				end
				Social.claimSeason(state, lastWeek)
				local income = PlayerDataService.incomePerSecond(player) or 0
				local paid = PlayerDataService.addCoins(
					player,
					math.max(1000, math.floor(income * seconds)),
					"TimedReward",
					"WeeklyRank"
				) or 0
				notify(player, `🌟 ¡Quedaste #{rank} la semana pasada! Premio: +{Format.number(paid)} monedas`)
				publish(player)
			end
			return
		end
	end
end

-- ----- Tablón del hub -----

local boardLines: { TextLabel } = {}
local boardFooter: TextLabel

local function buildBoard()
	local existing = Workspace:FindFirstChild("SeasonBoard")
	if existing then
		existing:Destroy()
	end
	local model = Instance.new("Model")
	model.Name = "SeasonBoard"
	local board = Instance.new("Part")
	board.Name = "Board"
	board.Anchored = true
	board.Size = Vector3.new(14, 12, 1)
	board.CFrame = BOARD_POSITION
	board.Material = Enum.Material.Basalt
	board.Color = Color3.fromRGB(36, 28, 42)
	board.Parent = model
	for _, x in { -7.5, 7.5 } do
		local post = Instance.new("Part")
		post.Anchored = true
		post.Size = Vector3.new(1.2, 14, 1.2)
		post.CFrame = BOARD_POSITION * CFrame.new(x, -0.5, 0)
		post.Material = Enum.Material.Basalt
		post.Color = Color3.fromRGB(58, 46, 66)
		post.Parent = model
		local lamp = Instance.new("Part")
		lamp.Anchored = true
		lamp.CanCollide = false
		lamp.Shape = Enum.PartType.Ball
		lamp.Size = Vector3.new(1.6, 1.6, 1.6)
		lamp.CFrame = BOARD_POSITION * CFrame.new(x, 7, 0)
		lamp.Material = Enum.Material.Neon
		lamp.Color = Color3.fromRGB(255, 196, 48)
		lamp.Parent = model
	end

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.2
	gui.Parent = board
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(20, 14, 34)
	frame.BorderSizePixel = 0
	frame.Parent = gui
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 24)
	padding.PaddingRight = UDim.new(0, 24)
	padding.PaddingTop = UDim.new(0, 16)
	padding.Parent = frame

	local function text(y: number, height: number, value: string, color: Color3, display: boolean): TextLabel
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Position = UDim2.fromOffset(0, y)
		label.Size = UDim2.new(1, 0, 0, height)
		label.TextScaled = true
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.FontFace = if display
			then Font.new("rbxasset://fonts/families/FredokaOne.json")
			else Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
		label.TextColor3 = color
		label.Text = value
		label.Parent = frame
		return label
	end
	text(0, 54, "🌟 TOP SEMANAL", Color3.fromRGB(255, 196, 48), true)
	text(54, 26, "Victorias en Torres del Caos esta semana", Color3.fromRGB(196, 184, 222), false)
	for i = 1, Social.SEASON_TOP do
		boardLines[i] = text(92 + (i - 1) * 32, 28, "", Color3.new(1, 1, 1), false)
	end
	boardFooter = text(92 + Social.SEASON_TOP * 32 + 6, 24, "", Color3.fromRGB(70, 220, 110), false)
	model.Parent = Workspace
end

local MEDALS = { "🥇", "🥈", "🥉" }

local function refreshBoard()
	local now = os.time()
	local top = fetchTop(Social.weekIndex(now))
	for i, label in boardLines do
		local entry = top and top[i]
		if entry then
			label.Text = `{MEDALS[i] or `{i}.`}  {nameOf(entry.userId)} — {entry.wins}`
		elseif top == nil and i == 1 then
			label.Text = "Ranking no disponible ahora mismo"
		else
			label.Text = if i == 1 then "¡Gana una ronda para aparecer aquí!" else ""
		end
	end
	local left = Social.secondsToNextWeek(now)
	boardFooter.Text =
		`Premios para el top 10 · se reinicia en {math.floor(left / 86400)}d {math.floor(left % 86400 / 3600)}h`
end

-- ===== Amigos =====

local friendCache: { [string]: boolean } = {}

local function areFriends(a: Player, b: Player): boolean
	local low, high = math.min(a.UserId, b.UserId), math.max(a.UserId, b.UserId)
	local key = `{low}:{high}`
	if friendCache[key] == nil then
		local ok, result = pcall(function()
			return a:IsFriendsWith(b.UserId)
		end)
		friendCache[key] = ok and result == true
	end
	return friendCache[key]
end

local function refreshFriends()
	local players = Players:GetPlayers()
	for _, player in players do
		local count = 0
		for _, other in players do
			if other ~= player and areFriends(player, other) then
				count += 1
			end
		end
		player:SetAttribute("FriendsHere", count)
		player:SetAttribute("FriendBonus", Social.friendMultiplier(count))
	end
end

-- ===== Arranque =====

-- Se llama al cargar los datos del jugador (después de loadProgress).
function SocialService.load(player: Player)
	local profile = PlayerDataService.get(player)
	local progress = profile and profile.data.progress
	if progress == nil then
		return
	end
	local state, repaired = Social.sanitize(progress.social)
	progress.social = state
	if repaired then
		warn(`[SocialService] logros de {player.Name} reparados al cargar`)
	end
	loaded[player] = true
	publish(player)
	-- Cada vez que el personaje recibe una cabeza (al aparecer y cuando Roblox la cambia al cargar el
	-- avatar) el cartel se vuelve a poner apuntando a la cabeza nueva.
	local function watch(character: Model)
		character.ChildAdded:Connect(function(child)
			if child.Name == "Head" then
				task.defer(applyTitle, player)
			end
		end)
		applyTitle(player)
	end
	if player.Character then
		watch(player.Character)
	end
	player.CharacterAdded:Connect(watch)
	player:GetAttributeChangedSignal("PremiumPass"):Connect(function()
		applyTitle(player)
	end)
	checkAchievements(player)
	task.spawn(claimSeason, player)
end

function SocialService.start(options: Options)
	notify = options.notify

	options.setTitleRemote.OnServerEvent:Connect(function(player: Player, id: any)
		if not loaded[player] or not titleLimiter:allow(player.UserId, os.clock()) then
			return
		end
		local state = stateOf(player)
		if state == nil or (id ~= nil and type(id) ~= "string") or (type(id) == "string" and #id > 40) then
			return
		end
		if Social.setTitle(state, id) then
			publish(player)
			applyTitle(player)
		end
	end)

	Players.PlayerAdded:Connect(function()
		task.defer(refreshFriends)
	end)
	Players.PlayerRemoving:Connect(function(player)
		loaded[player] = nil
		titleLimiter:forget(player.UserId)
		task.defer(refreshFriends)
	end)
	refreshFriends()

	buildBoard()
	task.spawn(function()
		while true do
			refreshBoard()
			task.wait(BOARD_REFRESH_SECONDS)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(CHECK_SECONDS)
			for player in loaded do
				checkAchievements(player)
			end
		end
	end)
end

return SocialService
