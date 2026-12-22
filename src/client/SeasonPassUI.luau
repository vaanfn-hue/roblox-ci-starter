--!strict
-- SeasonPassUI: el pase de temporada gratis.
--   · Botón 🎟️ en el marcador, con los premios que tienes por cobrar.
--   · Panel con tu nivel, la barra de experiencia y el camino de 30 premios (se desliza de lado).
-- Lo decide todo el servidor (SeasonPassService): llega en el atributo "SeasonPass" y se pide cobrar
-- con el remoto del mismo nombre.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PetPowers = require(ReplicatedStorage.Shared.PetPowers)
local Pets = require(ReplicatedStorage.Shared.Pets)
local SeasonPass = require(ReplicatedStorage.Shared.SeasonPass)
local Shop = require(ReplicatedStorage.Shared.Shop)
local CoinShopUI = require(script.Parent.CoinShopUI)
local Effects = require(script.Parent.Effects)
local PetModels = require(script.Parent.PetModels)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local player = Players.LocalPlayer
local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("SeasonPass") :: RemoteFunction

local SeasonPassUI = {}

local CARD = Vector2.new(132, 214)
local GAP = 10
local MIN_XP_POPUP = 10 -- los goteos (Núcleo, orbes) no sacan número flotante
local REASONS: { [string]: string } = {
	lleno = "Sin hueco: suelta una mascota o espera a que baje la poción",
	rapido = "Espera un momento",
	datos = "Cargando tus datos…",
}

type Card = { frame: TextButton, state: TextLabel, stroke: UIStroke, level: TextLabel }

local function detailOf(reward: SeasonPass.Reward): string
	if reward.kind == "coins" then
		return `{math.floor(reward.seconds / 60 * 10) / 10} min de ingresos`
	elseif reward.kind == "pet" then
		local kind = Pets.kind(reward.id :: string) :: Pets.Kind
		return `+{math.floor(kind.bonus * 100)} % · {PetPowers.describe(kind.id)}`
	end
	local item = Shop.item(reward.id) :: Shop.Item
	return if item.exclusive then "Exclusivo del pase" else "10 min"
end

-- Mascotas y cosméticos en 3D; monedas, con su icono.
local function preview(parent: Instance, reward: SeasonPass.Reward)
	local place = {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 30),
		Size = UDim2.fromOffset(92, 92),
		ZIndex = 11,
	}
	if reward.kind == "coins" then
		place.Position = UDim2.new(0.5, 0, 0, 42)
		Theme.icon(parent, Theme.icons.coin, 68, place)
		return
	elseif reward.kind == "item" then
		place.Position = UDim2.new(0.5, 0, 0, 14)
		place.Size = UDim2.fromOffset(122, 122)
		CoinShopUI.viewport(parent, Shop.item(reward.id) :: Shop.Item, place)
		return
	end
	local frame = Theme.new("ViewportFrame", {
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(180, 170, 200),
		LightColor = Color3.fromRGB(255, 245, 230),
		LightDirection = Vector3.new(-1, -1.4, 1),
	}, parent)
	for key, value in place do
		(frame :: any)[key] = value
	end
	local model = PetModels.pet(reward.id :: string)
	if model == nil then
		return
	end
	local extents = model:GetExtentsSize()
	local camera = Instance.new("Camera")
	camera.FieldOfView = 40
	-- Las mascotas miran hacia -Z: la cámara se pone delante, un poco de lado.
	local direction = Vector3.new(-0.45, 0.25, -1).Unit
	camera.CFrame = CFrame.lookAt(direction * math.max(extents.X, extents.Y, extents.Z) * 1.8, Vector3.zero)
	camera.Parent = frame
	frame.CurrentCamera = camera
	model.Parent = frame
end

local function makeCard(parent: Instance, level: number, reward: SeasonPass.Reward): Card
	local accent = if reward.special then Theme.colors.gold else Theme.colors.purple
	local frame = Theme.new("TextButton", {
		Name = `Level{level}`,
		LayoutOrder = level,
		Size = UDim2.fromOffset(CARD.X, CARD.Y),
		AutoButtonColor = false,
		Text = "",
		BackgroundColor3 = Theme.colors.card,
		ZIndex = 10,
	}, parent)
	Theme.corner(frame, 12)
	Theme.gradient(frame, accent:Lerp(Color3.new(1, 1, 1), 0.5), Color3.fromRGB(150, 140, 180))
	local stroke = Theme.stroke(frame, accent, 2, 0.2)
	local number = Theme.title(frame, {
		Position = UDim2.fromOffset(0, 4),
		Size = UDim2.new(1, 0, 0, 24),
		Text = `Nivel {level}`,
		ZIndex = 11,
	}, 18)
	preview(frame, reward)
	Theme.label(frame, {
		Name = "Reward",
		Position = UDim2.fromOffset(6, 124),
		Size = UDim2.new(1, -12, 0, 22),
		Text = reward.name,
		TextColor3 = if reward.special then Theme.colors.yellow else Theme.colors.text,
		ZIndex = 11,
	}, 16)
	Theme.label(frame, {
		Name = "Detail",
		Position = UDim2.fromOffset(6, 146),
		Size = UDim2.new(1, -12, 0, 28),
		Text = detailOf(reward),
		TextColor3 = Theme.colors.muted,
		TextWrapped = true,
		ZIndex = 11,
	}, 13)
	local state = Theme.label(frame, {
		Name = "State",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -7),
		Size = UDim2.new(1, -16, 0, 28),
		BackgroundTransparency = 0,
		BackgroundColor3 = Theme.colors.dark,
		ZIndex = 11,
	}, 16)
	Theme.corner(state, 999)
	return { frame = frame, state = state, stroke = stroke, level = number }
end

local function readState(): SeasonPass.State?
	local raw = player:GetAttribute("SeasonPass")
	if type(raw) ~= "string" then
		return nil
	end
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	if not ok or type(decoded) ~= "table" or type(decoded.season) ~= "number" then
		return nil
	end
	return (SeasonPass.sanitize(decoded, decoded.season))
end

function SeasonPassUI.start(gui: ScreenGui, hud: Frame)
	local open = Theme.button(hud, Theme.colors.gold, {
		Name = "SeasonPass",
		LayoutOrder = 8,
		Size = UDim2.fromOffset(52, 58),
		Text = "🎟️",
	})
	local pip = Theme.label(open, {
		Name = "Pip",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, 4, 1, 4),
		Size = UDim2.fromOffset(30, 20),
		BackgroundTransparency = 0,
		BackgroundColor3 = Theme.colors.red,
		Visible = false,
		ZIndex = open.ZIndex + 2,
	}, 14)
	Theme.corner(pip, 10)

	local panel = Theme.panel(gui, {
		Name = "SeasonPassPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(900, 440),
		Visible = false,
		ZIndex = 8,
	})
	local border = panel:FindFirstChildOfClass("UIStroke") :: UIStroke
	border.Color = Theme.colors.gold
	border.Transparency = 0.15
	Theme.padding(panel, 16)
	Theme.badge(panel, "🎟️", Theme.colors.gold, 44, { ZIndex = 9 })
	local title = Theme.title(panel, {
		Position = UDim2.fromOffset(56, 0),
		Size = UDim2.new(1, -350, 0, 28),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 9,
	}, 26)
	local subtitle = Theme.label(panel, {
		Position = UDim2.fromOffset(56, 28),
		Size = UDim2.new(1, -350, 0, 20),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Theme.colors.muted,
		ZIndex = 9,
	}, 16)
	local claimAll = Theme.button(panel, Theme.colors.green, {
		Name = "ClaimAll",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -54, 0, 0),
		Size = UDim2.fromOffset(210, 44),
		Text = "Cobrar todo",
		ZIndex = 9,
	})
	local close = Theme.button(panel, Theme.colors.red, {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(44, 44),
		Text = "X",
		ZIndex = 9,
	})

	-- Nivel y barra de experiencia.
	local levelText = Theme.title(panel, {
		Position = UDim2.fromOffset(0, 62),
		Size = UDim2.fromOffset(120, 30),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Theme.colors.yellow,
		ZIndex = 9,
	}, 24)
	local track = Theme.new("Frame", {
		Position = UDim2.fromOffset(128, 66),
		Size = UDim2.new(1, -128, 0, 24),
		BackgroundColor3 = Color3.fromRGB(20, 14, 30),
		BorderSizePixel = 0,
		ZIndex = 9,
	}, panel)
	Theme.corner(track, 12)
	local fill = Theme.new("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 10,
	}, track)
	Theme.corner(fill, 12)
	Theme.gradient(fill, Theme.colors.yellow, Theme.colors.orange, 90)
	local xpText = Theme.title(track, { Size = UDim2.fromScale(1, 1), ZIndex = 11 }, 16)

	local list = Theme.new("ScrollingFrame", {
		Name = "Track",
		Position = UDim2.fromOffset(0, 106),
		Size = UDim2.new(1, 0, 0, CARD.Y + 26),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 8,
		ScrollBarImageColor3 = Theme.colors.gold,
		CanvasSize = UDim2.fromOffset(SeasonPass.LEVELS * (CARD.X + GAP) + 8, 0),
		ScrollingDirection = Enum.ScrollingDirection.X,
		ZIndex = 9,
	}, panel) :: ScrollingFrame
	Theme.new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, GAP),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, list)
	Theme.new("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4) }, list)

	local xp = SeasonPass.XP
	Theme.label(panel, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 44),
		TextColor3 = Theme.colors.muted,
		TextWrapped = true,
		Text = `Gana experiencia: ronda +{xp.round} · victoria +{xp.win} · eliminación +{xp.kill} · `
			.. `Núcleo +{xp.nucleus}/s · misión +{xp.quest} · cofre de misiones +{xp.chest}`,
		ZIndex = 9,
	}, 16)

	local cards: { Card } = {}
	local busy = false

	local function ask(what: any, from: GuiObject)
		if busy then
			return
		end
		busy = true
		local ok, result = pcall(function()
			return remote:InvokeServer(what)
		end)
		busy = false
		if not ok or type(result) ~= "table" then
			return
		end
		if not result.ok then
			Sfx.play("error")
			local why = REASONS[result.reason or ""] or "Aún no puedes cobrarlo"
			Effects.floatText(Effects.centerOf(from), why, Theme.colors.red)
			return
		end
		Sfx.play("buy")
		local best: SeasonPass.Reward? = nil
		for _, level in result.levels do
			local reward = SeasonPass.REWARDS[level]
			Theme.pop(cards[level].frame, 0.12)
			if reward.special then
				best = reward
			end
		end
		Effects.burstUI(Effects.centerOf(from), Theme.colors.gold, 22)
		if best then
			Sfx.play("legendary")
			local hint = if best.kind == "pet" then "Póntela en el panel de mascotas" else "Ya lo llevas puesto"
			Effects.bigText(`¡{best.name}!`, Theme.colors.gold, hint)
		end
		if result.reason then
			-- "Cobrar todo" a medias: alguno no se ha podido dar.
			Effects.floatText(Effects.centerOf(claimAll), REASONS[result.reason] or "Falta alguno", Theme.colors.red)
		end
	end

	for level, reward in SeasonPass.REWARDS do
		local card = makeCard(list, level, reward)
		cards[level] = card
		card.frame.Activated:Connect(function()
			ask(level, card.frame)
		end)
	end

	local lastXp: number? = nil
	local lastSeason = 0
	local function refresh()
		local state = readState()
		if state == nil then
			title.Text = "Pase de temporada"
			subtitle.Text = "Cargando…"
			return
		end
		local level = SeasonPass.levelOf(state.xp)
		local ready = #SeasonPass.unclaimed(state)
		local left = SeasonPass.secondsLeft(os.time())
		local days, hours = left // 86400, left % 86400 // 3600
		title.Text = `Pase de temporada {state.season} · GRATIS`
		subtitle.Text = `Acaba en {if days > 0 then `{days} días y {hours} h` else `{hours} h`}`
		levelText.Text = `Nivel {level}`
		if level >= SeasonPass.LEVELS then
			fill.Size = UDim2.fromScale(1, 1)
			xpText.Text = "¡Pase completado!"
		else
			local have = state.xp - SeasonPass.totalFor(level)
			local need = SeasonPass.cost(level + 1)
			fill.Size = UDim2.fromScale(math.clamp(have / need, 0, 1), 1)
			xpText.Text = `{have} / {need} para el nivel {level + 1}`
		end
		pip.Visible = ready > 0
		pip.Text = tostring(ready)
		claimAll.Text = if ready > 0 then `Cobrar todo ({ready})` else "Nada por cobrar"
		Theme.setAccent(claimAll, if ready > 0 then Theme.colors.green else Theme.colors.disabled)
		for index, card in cards do
			local reached = index <= level
			local claimed = state.claimed[index]
			card.state.Text = if claimed then "✓ Cobrado" elseif reached then "¡COBRAR!" else "🔒"
			card.state.BackgroundColor3 = if reached and not claimed then Theme.colors.green else Theme.colors.dark
			card.stroke.Thickness = if reached and not claimed then 4 else 2
			card.level.TextColor3 = if reached then Theme.colors.yellow else Theme.colors.muted
		end
		if lastXp and lastSeason == state.season and state.xp - lastXp >= MIN_XP_POPUP then
			Theme.pop(open, 0.2)
			local at = Effects.centerOf(open) + Vector2.new(0, 44)
			Effects.floatText(at, `+{state.xp - lastXp} exp.`, Theme.colors.gold)
		end
		lastXp, lastSeason = state.xp, state.season
	end

	open.Activated:Connect(function()
		Sfx.play("click")
		panel.Visible = not panel.Visible
		local state = readState()
		if panel.Visible and state then
			-- Empieza por el primer premio sin cobrar (o el siguiente nivel).
			local target = SeasonPass.unclaimed(state)[1] or SeasonPass.levelOf(state.xp) + 1
			list.CanvasPosition = Vector2.new(math.max(0, (target - 3) * (CARD.X + GAP)), 0)
			refresh()
		end
	end)
	close.Activated:Connect(function()
		panel.Visible = false
	end)
	claimAll.Activated:Connect(function()
		ask("all", claimAll)
	end)
	player:GetAttributeChangedSignal("SeasonPass"):Connect(refresh)
	refresh()
end

return SeasonPassUI
