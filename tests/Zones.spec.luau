--!strict
local fs = require("@lune/fs")
local serde = require("@lune/serde")

local Test = require("./lib/Test")
local Zones = require("../src/shared/Zones")

local describe, it, expect = Test.describe, Test.it, Test.expect

local bosque = Zones.get("bosque") :: Zones.Zone

describe("Zones", function()
	it("una zona nueva empieza cerrada", function()
		expect(Zones.isUnlocked(Zones.newState(), "bosque")).toBe(false)
	end)

	it("desbloquear devuelve un estado nuevo y no toca el anterior", function()
		local before = Zones.newState()
		local after = Zones.unlock(before, "bosque") :: Zones.State
		expect(Zones.isUnlocked(after, "bosque")).toBe(true)
		expect(Zones.isUnlocked(before, "bosque")).toBe(false)
	end)

	it("no se desbloquea dos veces ni una zona inventada", function()
		local state = Zones.unlock(Zones.newState(), "bosque") :: Zones.State
		local again, reason = Zones.unlock(state, "bosque")
		expect(again).toBeNil()
		expect(reason).toBe("ya")
		local _, unknown = Zones.unlock(state, "luna")
		expect(unknown).toBe("no_existe")
	end)

	it("encuentra la zona de un punto del mapa", function()
		expect((Zones.at(356, 0) :: Zones.Zone).id).toBe("bosque")
		expect(Zones.at(0, 0)).toBeNil() -- zona inicial
		expect(Zones.at(356, 150)).toBeNil()
	end)

	it("el bonus solo cuenta dentro y con la zona pagada", function()
		local closed = Zones.newState()
		local open = Zones.unlock(closed, "bosque") :: Zones.State
		expect(Zones.multiplierAt(closed, 356, 0)).toBe(1) -- colarse sin pagar no da nada
		expect(Zones.multiplierAt(open, 356, 0)).toBe(bosque.bonus)
		expect(Zones.multiplierAt(open, 0, 0)).toBe(1)
	end)

	it("mejor bonus y siguiente zona por abrir", function()
		local closed = Zones.newState()
		local open = Zones.unlock(closed, "bosque") :: Zones.State
		expect(Zones.bestBonus(closed)).toBe(1)
		expect(Zones.bestBonus(open)).toBe(bosque.bonus)
		expect((Zones.nextLocked(closed) :: Zones.Zone).id).toBe("bosque")
	end)

	it("atributo: ida y vuelta, ignorando basura y repetidas", function()
		local open = Zones.unlock(Zones.newState(), "bosque") :: Zones.State
		expect(Zones.decode(Zones.encode(open))).toEqual({ "bosque" })
		expect(Zones.decode("bosque,luna,bosque")).toEqual({ "bosque" })
		expect(#Zones.decode(nil)).toBe(0)
	end)

	it("repara datos guardados rotos", function()
		local state, repaired = Zones.sanitize({ unlocked = { "bosque", "bosque", 5, "luna" } })
		expect(state.unlocked).toEqual({ "bosque" })
		expect(repaired).toBe(true)
		local fresh, freshRepaired = Zones.sanitize(nil)
		expect(#fresh.unlocked).toBe(0)
		expect(freshRepaired).toBe(false)
		local _, badRepaired = Zones.sanitize("rota")
		expect(badRepaired).toBe(true)
	end)
end)

-- Las piezas del mapa (default.project.json) y los límites de Zones.LIST tienen que coincidir:
-- si alguien mueve el suelo o la barrera y no el código (o al revés), esto falla.
describe("Zones en el mapa", function()
	local project = serde.decode("json", fs.readFile("default.project.json"))

	it("cada zona tiene suelo y barrera en el mapa", function()
		for _, zone in Zones.LIST do
			local model = project.tree.Workspace.Zones[zone.name]
			expect(model ~= nil).toBe(true)
			expect(model.Floor ~= nil and model.Barrier ~= nil).toBe(true)
		end
	end)

	it("el suelo ocupa exactamente los límites de la zona", function()
		for _, zone in Zones.LIST do
			local floor = project.tree.Workspace.Zones[zone.name].Floor["$properties"]
			local size, pos = floor.Size, floor.Position
			expect(pos[1] - size[1] / 2).toBe(zone.minX)
			expect(pos[1] + size[1] / 2).toBe(zone.maxX)
			expect(pos[3] - size[3] / 2).toBe(zone.minZ)
			expect(pos[3] + size[3] / 2).toBe(zone.maxZ)
		end
	end)

	it("la barrera está en la entrada y cubre todo el ancho", function()
		for _, zone in Zones.LIST do
			local barrier = project.tree.Workspace.Zones[zone.name].Barrier["$properties"]
			expect(barrier.Position[1]).toBe(zone.minX)
			expect(barrier.Size[3] >= zone.maxZ - zone.minZ).toBe(true)
		end
	end)
end)

return {}
