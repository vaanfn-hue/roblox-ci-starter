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

	it("el marcador sube a la franja de arriba sin tocar los botones de Roblox", function()
		for _, screen in { { 1736, 823 }, { 1280, 720 }, { 1375, 1032 }, { 685, 338 }, { 750, 402 } } do
			local width, height = screen[1], screen[2]
			local scale = ScreenFit.scale(width, height, width, height - 58)
			local row = ScreenFit.topRow(870, scale, width, { left = 164, right = width, height = 58 })
			local half = 870 * scale * row.scale / 2
			expect(row.raise > 0).toBe(true)
			expect(width / 2 + row.x - half >= 164).toBe(true)
			expect(width / 2 + row.x + half <= width).toBe(true)
			-- El marcador de la ronda (en 70) queda bajo los botones y bajo el marcador.
			local status = 58 + 70 * scale - row.below
			expect(status >= 58).toBe(true)
			local hudBottom = 58 + 10 * scale - row.raise + 58 * scale * row.scale
			expect(status >= hudBottom).toBe(true)
		end
	end)

	it("si no hay sitio arriba, el marcador se queda donde estaba", function()
		expect(ScreenFit.topRow(870, 1, 700, { left = 164, right = 700, height = 58 }).raise).toBe(0)
		expect(ScreenFit.topRow(870, 1, 1280, { left = 0, right = 1280, height = 0 }).raise).toBe(0)
	end)
end)
