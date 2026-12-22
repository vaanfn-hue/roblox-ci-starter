--!strict
-- Panel de resultados de Torres del Caos: lo manda el servidor (RoundService) al acabar cada ronda
-- a quienes han jugado. Solo enseña datos: no decide nada. Se cierra solo o con el botón.
-- Si has ganado: confeti, destello dorado y fanfarria. Si no: entrada más sobria.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Effects = require(script.Parent.Effects)
local Format = require(ReplicatedStorage.Shared.Format)
local RoundResults = require(ReplicatedStorage.Shared.RoundResults)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local player = Players.LocalPlayer

local RoundResultsUI = {}

local MAX_ROWS = 8
local ROW_HEIGHT = 32
local SHOW_SECONDS = 10
local STATUS_TEXT = { ganador = "En pie", eliminado = "Eliminado", abandono = "Abandonó" }
local MEDALS = { "🥇", "🥈", "🥉" }

function RoundResultsUI.start(gui: ScreenGui)
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("RoundResults") :: RemoteEvent

	local panel = Theme.panel(gui, {
		Name = "RoundResults",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.46),
		Size = UDim2.fromOffset(500, 170 + MAX_ROWS * ROW_HEIGHT),
		BackgroundTransparency = 0.06,
		Visible = false,
		ZIndex = 12,
	})
	Theme.fit(panel, gui)
	local border = panel:FindFirstChildOfClass("UIStroke") :: UIStroke
	border.Thickness = 3
	border.Transparency = 0

	local title = Theme.title(panel, {
		Name = "Title",
		Position = UDim2.fromOffset(16, 12),
		Size = UDim2.new(1, -32, 0, 40),
		ZIndex = 13,
	}, 38)
	local titleGradient = Theme.gradient(title, Color3.new(1, 1, 1), Theme.colors.yellow)
	-- Tu progreso: victorias, racha (con su bonus) y récord de tiempo.
	local you = Theme.label(panel, {
		Name = "You",
		Position = UDim2.fromOffset(16, 56),
		Size = UDim2.new(1, -32, 0, 24),
		TextColor3 = Theme.colors.blue,
		ZIndex = 13,
	}, 20)
	Theme.label(panel, {
		Name = "Header",
		Position = UDim2.fromOffset(16, 88),
		Size = UDim2.new(1, -32, 0, 20),
		TextColor3 = Theme.colors.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		FontFace = Font.new(Theme.FONT, Enum.FontWeight.Medium),
		Text = "   #     Jugador                              Tiempo       Premio",
		ZIndex = 13,
	}, 16)
	local list = Theme.new("Frame", {
		Name = "Rows",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(16, 112),
		Size = UDim2.new(1, -32, 0, MAX_ROWS * ROW_HEIGHT),
		ZIndex = 13,
	}, panel)

	local close = Theme.button(panel, Theme.colors.purple, {
		Name = "Close",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0.5, 8, 1, -12),
		Size = UDim2.fromOffset(160, 40),
		Text = "Cerrar",
		ZIndex = 13,
	})
	-- Otra partida al momento, sin volver andando a la entrada.
	local again = Theme.button(panel, Theme.colors.orange, {
		Name = "PlayAgain",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(0.5, -8, 1, -12),
		Size = UDim2.fromOffset(200, 40),
		Text = "⚔️ JUGAR OTRA",
		ZIndex = 13,
	})
	local queueRemote = ReplicatedStorage.Remotes:WaitForChild("TowerQueue") :: RemoteEvent
	again.Activated:Connect(function()
		Sfx.play("click")
		panel.Visible = false
		if player:GetAttribute("TowerQueued") ~= true then
			queueRemote:FireServer()
		end
	end)

	local shownId = 0
	close.Activated:Connect(function()
		Sfx.play("click")
		panel.Visible = false
	end)

	remote.OnClientEvent:Connect(function(payload: any)
		if type(payload) ~= "table" or type(payload.rows) ~= "table" then
			return
		end
		shownId += 1
		local myId = shownId
		-- Si acabas de caer, primero se ve "¡ELIMINADO!" entero y después la tabla.
		task.wait(0.25) -- por si el aviso de la caída llega un instante después que los resultados
		Effects.waitBigText()
		if shownId ~= myId or player:GetAttribute("InTowerRound") == true then
			return -- han llegado otros resultados o ya estás en la ronda siguiente
		end
		title.Text = tostring(payload.title or "Resultados")
		local mine = payload.you
		local won = type(mine) == "table" and mine.won == true
		if type(mine) == "table" then
			local streak = tonumber(mine.streak) or 0
			local bonus = tonumber(mine.bonus) or 1
			local streakText = if streak > 1 then `🔥 Racha {streak} (premio x{bonus})` else `🔥 Racha {streak}`
			local best = RoundResults.formatTime(tonumber(mine.bestSeconds) or 0)
			local record = if mine.newRecord == true then " ¡nuevo!" else ""
			you.Text = `🏆 Victorias {tonumber(mine.wins) or 0} · {streakText} · ⏱ Récord {best}{record}`
		else
			you.Text = ""
		end
		for _, child in list:GetChildren() do
			child:Destroy()
		end
		for index, row in payload.rows do
			if index > MAX_ROWS or type(row) ~= "table" then
				break
			end
			local isMe = row.userId == player.UserId
			local winner = row.status == "ganador"
			local place = tonumber(row.place) or index
			local line = Theme.new("Frame", {
				Name = `Row{index}`,
				Position = UDim2.fromOffset(0, (index - 1) * ROW_HEIGHT),
				Size = UDim2.new(1, 0, 0, ROW_HEIGHT - 4),
				BackgroundColor3 = if winner
					then Theme.colors.gold
					elseif isMe then Theme.colors.blue
					else Theme.colors.card,
				BackgroundTransparency = if winner or isMe then 0.7 else 0.3,
				ZIndex = 13,
			}, list)
			Theme.corner(line, 8)
			Theme.label(line, {
				Name = "Text",
				Position = UDim2.fromOffset(8, 0),
				Size = UDim2.new(1, -16, 1, 0),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextColor3 = if winner then Theme.colors.yellow else Theme.colors.text,
				FontFace = Font.new(Theme.FONT, if isMe then Enum.FontWeight.Heavy else Enum.FontWeight.Medium),
				Text = string.format(
					"%s  %s · %s   ⏱ %s   💰 +%s",
					MEDALS[place] or `{place}.`,
					tostring(row.name),
					STATUS_TEXT[row.status] or "",
					RoundResults.formatTime(tonumber(row.survived) or 0),
					Format.number(tonumber(row.reward) or 0)
				),
				ZIndex = 14,
			}, 18)
			-- Las filas entran una a una.
			local scale = Theme.scaleOf(line)
			scale.Scale = 0
			task.delay(0.15 + index * 0.07, function()
				Theme.tween(scale, 0.3, { Scale = 1 }, Enum.EasingStyle.Back)
			end)
		end

		border.Color = if won then Theme.colors.gold else Theme.colors.purple
		titleGradient.Color = if won
			then ColorSequence.new(Color3.new(1, 1, 1), Theme.colors.yellow)
			else ColorSequence.new(Color3.new(1, 1, 1), Theme.colors.muted)
		panel.Visible = true
		local scale, rest = Theme.scaleOf(panel), Theme.restScale(panel)
		scale.Scale = rest * 0.5
		Theme.tween(scale, 0.45, { Scale = rest }, Enum.EasingStyle.Back)
		if won then
			Effects.confetti()
			Effects.flash(Theme.colors.gold, 0.4, 0.8)
			Sfx.play("victory")
		else
			Sfx.play("whoosh")
		end
		task.delay(SHOW_SECONDS, function()
			if shownId == myId then
				panel.Visible = false
			end
		end)
	end)
end

return RoundResultsUI
