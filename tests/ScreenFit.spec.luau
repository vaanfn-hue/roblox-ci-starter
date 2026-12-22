--!strict
local Test = require("./lib/Test")
local ScreenFit = require("../src/shared/ScreenFit")

local describe, it, expect = Test.describe, Test.it, Test.expect

describe("ScreenFit", function()
	it("en 1280x720 todo sale a su tamaño", function()
		expect(ScreenFit.scale(1280, 720, 1280, 662)).toBe(1)
		expect(ScreenFit.isCompact(662)).toBe(false)
	end)

	it("en móvil la interfaz sale más grande que con la cuenta de PC", function()
		local phone = ScreenFit.scale(844, 390, 750, 332)
		expect(ScreenFit.isCompact(332)).toBe(true)
		expect(phone > 0.7).toBe(true)
		expect(phone > 390 / 720).toBe(true)
	end)

	it("en móvil el marcador y la barra de la ronda caben a lo ancho", function()
		for _, size in { { 667, 375 }, { 750, 390 }, { 915, 412 } } do
			local scale = ScreenFit.scale(size[1], size[2], size[1], size[2] - 58)
			expect(820 * scale <= size[1]).toBe(true)
		end
	end)

	it("nunca se sale de los límites en pantallas raras", function()
		expect(ScreenFit.scale(200, 100, 200, 60)).toBe(0.5)
		expect(ScreenFit.scale(7680, 4320, 7680, 4262)).toBe(1.3)
	end)

	it("los paneles grandes se encogen hasta caber y los pequeños no cambian", function()
		local scale = ScreenFit.scale(844, 390, 750, 332)
		local fit = ScreenFit.panel(900, 566, scale, 750, 390)
		expect(900 * scale * fit <= 750).toBe(true)
		expect(566 * scale * fit <= 390).toBe(true)
		expect(ScreenFit.panel(300, 200, scale, 750, 390)).toBe(1)
		expect(ScreenFit.panel(0, 0, scale, 750, 390)).toBe(1)
	end)

	it("en móvil los paneles altos van al lado de los botones de Roblox y los bajos debajo", function()
		local safe = { width = 685, height = 280 }
		local scale = ScreenFit.scale(685, 338, 685, 280)
		local tall = ScreenFit.phonePanel({ width = 680, height = 580 }, scale, safe, 338, 164)
		expect(tall.side).toBe(true)
		expect(680 * scale * tall.scale <= 685 - 164).toBe(true)
		expect(580 * scale * tall.scale <= 338).toBe(true)
		local low = ScreenFit.phonePanel({ width = 440, height = 300 }, scale, safe, 338, 164)
		expect(low.side).toBe(false)
		expect(low.scale).toBe(1)
	end)
end)
