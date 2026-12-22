--!strict
local Test = require("./lib/Test")
local Settings = require("../src/shared/Settings")

local describe, it, expect = Test.describe, Test.it, Test.expect

describe("Settings", function()
	it("sin ajustes guardados da los de por defecto sin marcar reparación", function()
		local s, repaired = Settings.sanitize(nil)
		expect(s.music).toBe(1)
		expect(s.sfx).toBe(1)
		expect(s.effects).toBe("auto")
		expect(repaired).toBe(false)
	end)

	it("conserva ajustes válidos", function()
		local s, repaired = Settings.sanitize({ music = 0.5, sfx = 0, effects = "low" })
		expect(s.music).toBe(0.5)
		expect(s.sfx).toBe(0)
		expect(s.effects).toBe("low")
		expect(repaired).toBe(false)
	end)

	it("corrige valores fuera de rango o de tipo raro", function()
		local s, repaired = Settings.sanitize({ music = 7, sfx = 0 / 0, effects = "ultra" })
		expect(s.music).toBe(1)
		expect(s.sfx).toBe(1)
		expect(s.effects).toBe("auto")
		expect(repaired).toBe(true)
		local _, bad = Settings.sanitize("hola")
		expect(bad).toBe(true)
	end)

	it("los botones recorren los pasos y vuelven al principio", function()
		expect(Settings.nextVolume(1)).toBe(0.5)
		expect(Settings.nextVolume(0.5)).toBe(0)
		expect(Settings.nextVolume(0)).toBe(1)
		expect(Settings.nextVolume(0.3)).toBe(1)
		expect(Settings.nextEffects("auto")).toBe("full")
		expect(Settings.nextEffects("full")).toBe("low")
		expect(Settings.nextEffects("low")).toBe("auto")
	end)

	it("automático reduce los efectos solo en pantallas táctiles", function()
		expect(Settings.reducedEffects("auto", true)).toBe(true)
		expect(Settings.reducedEffects("auto", false)).toBe(false)
		expect(Settings.reducedEffects("full", true)).toBe(false)
		expect(Settings.reducedEffects("low", false)).toBe(true)
	end)
end)

return {}
