--!strict
-- Panel de resultados de Torres del Caos: lo manda el servidor (RoundService) al acabar cada ronda
-- a quienes han jugado. Solo enseña datos: no decide nada. Se cierra solo o con el botón.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Format = require(ReplicatedStorage.Shared.Format)
local RoundResults = require(ReplicatedStorage.Shared.RoundResults)

local player = Players.LocalPlayer

local RoundResultsUI = {}

local FONT = "rbxasset://fonts/families/GothamSSm.json"
local MAX_ROWS = 8
local SHOW_SECONDS = 10
local STATUS_TEXT = { ganador = "En pie", eliminado = "Eliminado", abandono = "Abandonó" }

local function text(parent: Instance, name: string, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextScaled = true
	l.FontFace = Font.new(FONT, Enum.FontWeight.Medium)
	for key, value in props do
		(l :: any)[key] = value
	end
	l.Parent = parent
	return l
end

function RoundResultsUI.start(gui: ScreenGui)
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("RoundResults") :: RemoteEvent

	local panel = Instance.new("Frame")
	panel.Name = "RoundResults"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.45)
	panel.Size = UDim2.fromOffset(440, 148 + MAX_ROWS * 30)
	panel.BackgroundColor3 = Color3.fromRGB(35, 20, 55)
	panel.BackgroundTransparency = 0.08
	panel.Visible = false
	panel.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 14)
	corner.Parent = panel

	local title = text(panel, "Title", {
		Position = UDim2.fromOffset(16, 12),
		Size = UDim2.new(1, -32, 0, 34),
		FontFace = Font.new(FONT, Enum.FontWeight.Bold),
	})
	-- Tu progreso: victorias, racha (con su bonus) y récord de tiempo.
	local you = text(panel, "You", {
		Position = UDim2.fromOffset(16, 50),
		Size = UDim2.new(1, -32, 0, 22),
		TextColor3 = Color3.fromRGB(150, 220, 255),
		FontFace = Font.new(FONT, Enum.FontWeight.Bold),
		Text = "",
	})
	text(panel, "Header", {
		Position = UDim2.fromOffset(16, 80),
		Size = UDim2.new(1, -32, 0, 20),
		TextColor3 = Color3.fromRGB(200, 180, 230),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "  #    Jugador                         Tiempo     Premio",
	})
	local list = Instance.new("Frame")
	list.Name = "Rows"
	list.BackgroundTransparency = 1
	list.Position = UDim2.fromOffset(16, 104)
	list.Size = UDim2.new(1, -32, 0, MAX_ROWS * 30)
	list.Parent = panel

	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(0.5, 1)
	close.Position = UDim2.new(0.5, 0, 1, -10)
	close.Size = UDim2.fromOffset(140, 30)
	close.BackgroundColor3 = Color3.fromRGB(110, 70, 170)
	close.TextColor3 = Color3.new(1, 1, 1)
	close.TextScaled = true
	close.FontFace = Font.new(FONT, Enum.FontWeight.Bold)
	close.Text = "Cerrar"
	close.Parent = panel
	local closeCorner = Instance.new("UICorner")
	closeCorner.CornerRadius = UDim.new(0, 8)
	closeCorner.Parent = close

	local shownId = 0
	close.Activated:Connect(function()
		panel.Visible = false
	end)

	remote.OnClientEvent:Connect(function(payload: any)
		if type(payload) ~= "table" or type(payload.rows) ~= "table" then
			return
		end
		shownId += 1
		local myId = shownId
		title.Text = tostring(payload.title or "Resultados")
		local mine = payload.you
		if type(mine) == "table" then
			local streak = tonumber(mine.streak) or 0
			local bonus = tonumber(mine.bonus) or 1
			local streakText = if streak > 1 then `Racha {streak} (premio x{bonus})` else `Racha {streak}`
			local best = RoundResults.formatTime(tonumber(mine.bestSeconds) or 0)
			local record = if mine.newRecord == true then " ¡nuevo!" else ""
			you.Text = `Victorias {tonumber(mine.wins) or 0} · {streakText} · Récord {best}{record}`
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
			local color = if row.status == "ganador"
				then Color3.fromRGB(255, 215, 90)
				elseif isMe then Color3.fromRGB(150, 220, 255)
				else Color3.new(1, 1, 1)
			local status = STATUS_TEXT[row.status] or ""
			text(list, `Row{index}`, {
				Position = UDim2.fromOffset(0, (index - 1) * 30),
				Size = UDim2.new(1, 0, 0, 26),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextColor3 = color,
				FontFace = Font.new(FONT, if isMe then Enum.FontWeight.Bold else Enum.FontWeight.Medium),
				Text = string.format(
					"%d.  %s · %s   %s   +%s",
					tonumber(row.place) or index,
					tostring(row.name),
					status,
					RoundResults.formatTime(tonumber(row.survived) or 0),
					Format.number(tonumber(row.reward) or 0)
				),
			})
		end
		panel.Visible = true
		task.delay(SHOW_SECONDS, function()
			if shownId == myId then
				panel.Visible = false
			end
		end)
	end)
end

return RoundResultsUI
