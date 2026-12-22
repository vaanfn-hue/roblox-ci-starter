--!strict
-- MapHazards: lo que hace peligroso a cada mapa durante la ronda (reglas en TowerMaps, con tests).
-- Se engancha a las señales de RoundService, como ChaosEngine. El Volcán no tiene nada extra; el suelo
-- resbaladizo del Glaciar lo pone cada cliente (TowerMapClient), aquí solo se rompen los bloques.
-- El viento se anuncia en el atributo "Wind" de TowerGame (dirección; cero = no sopla).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TowerMaps = require(ReplicatedStorage.Shared.TowerMaps)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)
local Lightning = require(script.Parent.Lightning)
local RoundService = require(script.Parent.RoundService)

local MapHazards = {}

type Context = RoundService.RoundContext
type Notify = (player: Player, message: string) -> ()
type Tick = (elapsed: number) -> ()

local ICE_CRACK = Color3.fromRGB(225, 245, 255)

local rng = Random.new()

-- Altura de los pies y si pisa algo.
local function footing(player: Player): (BasePart?, number)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if root == nil or humanoid == nil or humanoid.FloorMaterial == Enum.Material.Air then
		return nil, 0
	end
	return root, root.Position.Y - root.Size.Y / 2 - humanoid.HipHeight
end

local function glacier(context: Context, notify: Notify): Tick
	local anchors: { [Player]: TowerMaps.Anchor } = {}
	local warned: { [Player]: boolean } = {}
	return function(elapsed)
		for _, player in context.alivePlayers() do
			local root, feet = footing(player)
			if root == nil then
				anchors[player] = nil
				continue
			end
			local x, z = root.Position.X, root.Position.Z
			local anchor, broke = TowerMaps.stillStep(anchors[player], x, z, elapsed)
			anchors[player] = anchor
			if broke then
				local cracked =
					context.items:crackAt(TowerRound.snap(x), TowerRound.blockY(feet), TowerRound.snap(z), ICE_CRACK)
				if cracked and not warned[player] then
					warned[player] = true
					notify(player, "🧊 ¡El hielo se rompe si te quedas quieto!")
				end
			end
		end
	end
end

local function storm(context: Context, notify: Notify, setWind: (Vector3) -> ()): Tick
	local angle = rng:NextNumber(0, 2 * math.pi)
	local gustAt = TowerMaps.WIND_FIRST
	local announced = false
	local boltAt = TowerMaps.BOLT_FIRST
	return function(elapsed)
		if not announced and elapsed >= gustAt - TowerMaps.WIND_WARNING then
			announced = true
			angle = TowerMaps.nextWind(angle, rng:NextNumber())
			setWind(Vector3.new(math.cos(angle), 0, math.sin(angle)))
		end
		if elapsed >= gustAt then
			gustAt += TowerMaps.WIND_EVERY
			announced = false
			context.items:gust(
				Vector3.new(math.cos(angle), 0, math.sin(angle)) * TowerMaps.WIND_SPEED,
				TowerMaps.WIND_BOT_FACTOR
			)
			setWind(Vector3.zero)
		end
		if elapsed >= boltAt then
			boltAt += TowerMaps.BOLT_EVERY
			local alive = context.alivePlayers()
			if #alive > 0 then
				local options = { arena = context.arena, items = context.items, notify = notify }
				Lightning.strike(options, alive[rng:NextInteger(1, #alive)])
			end
		end
	end
end

function MapHazards.start(options: { notify: Notify })
	local state = ReplicatedStorage:WaitForChild("TowerGame") :: Folder
	local current: { id: number, tick: Tick }? = nil

	local function setWind(direction: Vector3)
		state:SetAttribute("Wind", direction)
	end
	setWind(Vector3.zero)

	RoundService.roundStarted:connect(function(roundId: number, _players: { Player }, context: Context)
		if context.map.id == "glaciar" then
			current = { id = roundId, tick = glacier(context, options.notify) }
		elseif context.map.id == "tormenta" then
			current = { id = roundId, tick = storm(context, options.notify, setWind) }
		else
			current = nil
		end
	end)
	RoundService.roundTicked:connect(function(roundId: number, elapsed: number)
		local running = current
		if running and running.id == roundId then
			running.tick(elapsed)
		end
	end)
	RoundService.roundEnded:connect(function()
		current = nil
		setWind(Vector3.zero)
	end)
end

return MapHazards
