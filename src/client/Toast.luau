--!strict
-- Toast: mensajes cortos del servidor (remoto Notify), abajo y encima de los botones. Se van solos.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local notifyRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Notify") :: RemoteEvent

local Toast = {}

function Toast.start(gui: ScreenGui)
	local toast = Theme.panel(gui, {
		Name = "Toast",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -146),
		Size = UDim2.fromOffset(560, 40),
		Visible = false,
	})
	Theme.padding(toast, 7)
	local toastText = Theme.label(toast, { Name = "Text", Size = UDim2.fromScale(1, 1) }, 20)
	local toastId = 0
	notifyRemote.OnClientEvent:Connect(function(message: any)
		if type(message) ~= "string" then
			return
		end
		toastId += 1
		local thisToast = toastId
		toastText.Text = message
		toast.Visible = true
		toast.Position = UDim2.new(0.5, 0, 1, -118)
		Theme.tween(toast, 0.25, { Position = UDim2.new(0.5, 0, 1, -146) }, Enum.EasingStyle.Back)
		Theme.pop(toast, 0.08)
		local lower = string.lower(message)
		if string.find(lower, "falta") or string.find(lower, "no ") == 1 then
			Sfx.play("error")
		else
			Sfx.play("click")
		end
		task.delay(3.5, function()
			if toastId == thisToast then
				toast.Visible = false
			end
		end)
	end)
end

return Toast
