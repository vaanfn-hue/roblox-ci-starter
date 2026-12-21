--!strict
-- AchievementsUI: panel de logros y títulos. Un botón 🏅 en el marcador de arriba lo abre.
-- Enseña todos los logros (desbloqueados en color, el resto en gris con lo que hay que hacer) y deja
-- elegir el título que se ve sobre el personaje. Lo que hay desbloqueado y el título lo decide el
-- servidor (SocialService) y llega en los atributos Achievements y Title; aquí solo se muestra y se pide.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Social = require(ReplicatedStorage.Shared.Social)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local player = Players.LocalPlayer

local AchievementsUI = {}

local COLUMNS = 3
local CARD_W, CARD_H = 236, 104
local GAP = 10

local function unlockedSet(): { [string]: boolean }
	local set = {}
	local raw = player:GetAttribute("Achievements")
	if type(raw) == "string" then
		for id in string.gmatch(raw, "[^,]+") do
			set[id] = true
		end
	end
	return set
end

function AchievementsUI.start(gui: ScreenGui, hud: Frame, setTitleRemote: RemoteEvent)
	local open = Theme.button(hud, Theme.colors.purple, {
		Name = "Achievements",
		LayoutOrder = 9,
		Size = UDim2.fromOffset(52, 58),
		Text = "",
	})
	Theme.icon(open, Theme.icons.medal, 42, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		ZIndex = open.ZIndex + 1,
	})

	local rows = math.ceil(#Social.ACHIEVEMENTS / COLUMNS)
	local panel = Theme.panel(gui, {
		Name = "AchievementsPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(COLUMNS * (CARD_W + GAP) - GAP + 28, 128 + rows * (CARD_H + GAP)),
		Visible = false,
		ZIndex = 8,
	})
	local border = panel:FindFirstChildOfClass("UIStroke") :: UIStroke
	border.Color = Theme.colors.purple
	border.Transparency = 0.15
	Theme.padding(panel, 14)
	Theme.badge(panel, Theme.icons.medal, Theme.colors.purple, 40, { ZIndex = 9 })
	Theme.title(panel, {
		Position = UDim2.fromOffset(50, 0),
		Size = UDim2.new(1, -110, 0, 40),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Logros",
		ZIndex = 9,
	}, 30)
	local close = Theme.button(panel, Theme.colors.red, {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(40, 40),
		Text = "X",
		ZIndex = 9,
	})
	local summary = Theme.label(panel, {
		Name = "Summary",
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(1, -150, 0, 26),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Theme.colors.muted,
		ZIndex = 9,
	}, 18)
	local removeTitle = Theme.button(panel, Theme.colors.disabled, {
		Name = "RemoveTitle",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 44),
		Size = UDim2.fromOffset(140, 32),
		Text = "Quitar título",
		ZIndex = 9,
	})

	local grid = Theme.new("Frame", {
		Name = "Grid",
		Position = UDim2.fromOffset(0, 86),
		Size = UDim2.new(1, 0, 1, -86),
		BackgroundTransparency = 1,
		ZIndex = 9,
	}, panel)
	Theme.new("UIGridLayout", {
		CellSize = UDim2.fromOffset(CARD_W, CARD_H),
		CellPadding = UDim2.fromOffset(GAP, GAP),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, grid)

	type Card = { frame: Frame, badge: Frame, action: TextButton, achievement: Social.Achievement }
	local cards: { Card } = {}

	for order, achievement in Social.ACHIEVEMENTS do
		local frame = Theme.panel(grid, {
			LayoutOrder = order,
			BackgroundTransparency = 0.25,
			ZIndex = 9,
		})
		local badge = Theme.badge(frame, achievement.icon, Theme.colors.disabled, 46, {
			Position = UDim2.fromOffset(8, 8),
			ZIndex = 10,
		})
		Theme.title(frame, {
			Position = UDim2.fromOffset(62, 6),
			Size = UDim2.new(1, -68, 0, 24),
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = achievement.name,
			ZIndex = 10,
		}, 18)
		Theme.label(frame, {
			Position = UDim2.fromOffset(62, 30),
			Size = UDim2.new(1, -68, 0, 30),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextWrapped = true,
			TextColor3 = Theme.colors.muted,
			FontFace = Font.new(Theme.FONT, Enum.FontWeight.Medium),
			Text = achievement.description,
			ZIndex = 10,
		}, 13)
		local action = Theme.button(frame, Theme.colors.disabled, {
			Name = "Action",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -8),
			Size = UDim2.new(1, -16, 0, 30),
			ZIndex = 10,
		})
		action.Activated:Connect(function()
			local unlocked = unlockedSet()
			if not unlocked[achievement.id] or player:GetAttribute("Title") == achievement.id then
				return
			end
			Sfx.play("click")
			setTitleRemote:FireServer(achievement.id)
		end)
		table.insert(cards, { frame = frame, badge = badge, action = action, achievement = achievement })
	end

	local function refresh()
		local unlocked = unlockedSet()
		local current = player:GetAttribute("Title")
		local count = 0
		for _, card in cards do
			local a = card.achievement
			local has = unlocked[a.id] == true
			if has then
				count += 1
			end
			local rarity = Theme.rarity[a.rarity]
			local color = if has and rarity then rarity.color else Theme.colors.disabled
			local gradient = card.badge:FindFirstChildOfClass("UIGradient")
			if gradient then
				gradient.Color =
					ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.35), color:Lerp(Color3.new(0, 0, 0), 0.35))
			end
			local edge = card.frame:FindFirstChildOfClass("UIStroke")
			if edge then
				edge.Color = color
			end
			if not has then
				card.action.Text = `🔒 {a.title}`
				Theme.setAccent(card.action, Theme.colors.disabled)
			elseif current == a.id then
				card.action.Text = "✓ En uso"
				Theme.setAccent(card.action, Theme.colors.green)
			else
				card.action.Text = `Usar "{a.title}"`
				Theme.setAccent(card.action, color)
			end
		end
		local title = type(current) == "string" and Social.achievement(current)
		summary.Text =
			`{count}/{#Social.ACHIEVEMENTS} desbloqueados · título: {if title then title.title else "ninguno"}`
		removeTitle.Visible = if title then true else false
	end

	removeTitle.Activated:Connect(function()
		Sfx.play("click")
		setTitleRemote:FireServer("")
	end)
	player:GetAttributeChangedSignal("Achievements"):Connect(function()
		refresh()
		Theme.pop(open, 0.3)
	end)
	player:GetAttributeChangedSignal("Title"):Connect(refresh)
	refresh()

	local function setOpen(value: boolean)
		panel.Visible = value
		if value then
			refresh()
			Theme.pop(panel, 0.05)
		end
	end
	open.Activated:Connect(function()
		Sfx.play("click")
		setOpen(not panel.Visible)
	end)
	close.Activated:Connect(function()
		setOpen(false)
	end)
end

return AchievementsUI
