--!strict
local Test = require("./lib/Test")
local SaveData = require("../src/server/SaveData")

local describe, it, expect = Test.describe, Test.it, Test.expect

local NOW = 1_800_000_000
local EXPIRY = SaveData.LOCK_EXPIRY_SECONDS

local function stored(coins: number, lock: SaveData.Lock?): any
	return {
		version = SaveData.VERSION,
		wallet = { coins = coins, upgrades = 2, rebirths = 1 },
		lastSeen = NOW - 100,
		_lock = lock,
	}
end

describe("SaveData", function()
	describe("sanitize", function()
		it("sin datos es un jugador nuevo", function()
			local data, status = SaveData.sanitize(nil)
			expect(status).toBe("new")
			expect(data).toEqual(SaveData.default())
		end)

		it("una clave que solo tiene el bloqueo también es un jugador nuevo", function()
			local _, status = SaveData.sanitize({ _lock = { id = "a", at = NOW } })
			expect(status).toBe("new")
		end)

		it("datos válidos pasan sin cambios (y sin el bloqueo)", function()
			local data, status = SaveData.sanitize(stored(500, { id = "a", at = NOW }))
			expect(status).toBe("ok")
			expect(data).toEqual({
				version = SaveData.VERSION,
				wallet = { coins = 500, upgrades = 2, rebirths = 1 },
				lastSeen = NOW - 100,
			})
		end)

		it("repara valores corruptos en vez de fallar", function()
			local nan = 0 / 0
			local data, status = SaveData.sanitize({
				version = 1,
				wallet = { coins = -50, upgrades = 3.7, rebirths = nan },
				lastSeen = "ayer",
			})
			expect(status).toBe("repaired")
			expect(data).toEqual({ version = SaveData.VERSION, wallet = { coins = 0, upgrades = 3, rebirths = 0 } })
		end)

		it("repara un valor que ni siquiera es una tabla", function()
			local data, status = SaveData.sanitize("basura")
			expect(status).toBe("repaired")
			expect(data).toEqual(SaveData.default())
		end)

		it("repara infinito", function()
			local data = SaveData.sanitize({ version = 1, wallet = { coins = math.huge, upgrades = 0, rebirths = 0 } })
			expect((data :: SaveData.Data).wallet.coins).toBe(0)
		end)

		it("migra el formato antiguo sin versión", function()
			local data, status = SaveData.sanitize({ coins = 70, upgrades = 4, rebirths = 2, lastSeen = NOW })
			expect(status).toBe("migrated")
			expect(data).toEqual({
				version = SaveData.VERSION,
				wallet = { coins = 70, upgrades = 4, rebirths = 2 },
				lastSeen = NOW,
			})
		end)

		it("migra la versión 1 (sin mascotas) conservando la cartera", function()
			local data, status = SaveData.sanitize({
				version = 1,
				wallet = { coins = 4259, upgrades = 14, rebirths = 1 },
				lastSeen = NOW,
				_lock = { id = "a", at = NOW },
			})
			expect(status).toBe("migrated")
			expect(data).toEqual({
				version = SaveData.VERSION,
				wallet = { coins = 4259, upgrades = 14, rebirths = 1 },
				lastSeen = NOW,
			})
		end)

		it("conserva el bloque de mascotas como copia, no como la misma tabla", function()
			local raw = stored(5)
			raw.pets = { owned = { { id = 1, kind = "perro" } }, equipped = { 1 }, nextId = 2, hatched = 1 }
			local data = SaveData.sanitize(raw) :: SaveData.Data
			expect(data.pets).toEqual(raw.pets)
			data.pets.owned[1].kind = "dragon"
			expect(raw.pets.owned[1].kind).toBe("perro")
		end)

		it("unas mascotas que no son una tabla se descartan y se marca como reparado", function()
			local raw = stored(5)
			raw.pets = "rotas"
			local data, status = SaveData.sanitize(raw)
			expect(status).toBe("repaired")
			expect((data :: SaveData.Data).pets).toBeNil()
		end)

		it("migra la versión 2 conservando las mascotas y sin zonas", function()
			local pets = { owned = { { id = 1, kind = "gato" } }, equipped = { 1 }, nextId = 2, hatched = 1 }
			local data, status = SaveData.sanitize({
				version = 2,
				wallet = { coins = 10, upgrades = 1, rebirths = 0 },
				pets = pets,
				lastSeen = NOW,
			})
			expect(status).toBe("migrated")
			expect((data :: SaveData.Data).pets).toEqual(pets)
			expect((data :: SaveData.Data).zones).toBeNil()
		end)

		it("migra la versión 4 conservando el progreso y sin recibos; conserva los recibos guardados", function()
			local progress = { tower = { rounds = 3, wins = 1, bestSeconds = 40, streak = 1, bestStreak = 1 } }
			local data, status = SaveData.sanitize({
				version = 4,
				wallet = { coins = 10, upgrades = 1, rebirths = 0 },
				progress = progress,
				lastSeen = NOW,
			})
			expect(status).toBe("migrated")
			expect((data :: SaveData.Data).progress).toEqual(progress)
			expect((data :: SaveData.Data).purchases).toBeNil()

			local raw = stored(5)
			raw.purchases = { receipts = { "abc" } }
			expect((SaveData.sanitize(raw) :: SaveData.Data).purchases).toEqual(raw.purchases)
			raw.purchases = "roto"
			local broken, brokenStatus = SaveData.sanitize(raw)
			expect(brokenStatus).toBe("repaired")
			expect((broken :: SaveData.Data).purchases).toBeNil()
		end)

		it("conserva las zonas y descarta las que no son una tabla", function()
			local raw = stored(5)
			raw.zones = { unlocked = { "bosque" } }
			local data = SaveData.sanitize(raw) :: SaveData.Data
			expect(data.zones).toEqual(raw.zones)

			raw.zones = 7
			local broken, status = SaveData.sanitize(raw)
			expect(status).toBe("repaired")
			expect((broken :: SaveData.Data).zones).toBeNil()
		end)

		it("no toca datos de una versión más nueva del juego", function()
			local data, status = SaveData.sanitize({ version = SaveData.VERSION + 1, wallet = {} })
			expect(status).toBe("newer")
			expect(data).toBeNil()
		end)
	end)

	describe("secondsAway", function()
		it("sin lastSeen no hay tiempo fuera", function()
			expect(SaveData.secondsAway(nil, NOW)).toBe(0)
		end)

		it("cuenta los segundos desde el último guardado", function()
			expect(SaveData.secondsAway(NOW - 3600, NOW)).toBe(3600)
		end)

		it("nunca es negativo aunque los relojes estén desfasados", function()
			expect(SaveData.secondsAway(NOW + 30, NOW)).toBe(0)
		end)
	end)

	describe("acquire", function()
		it("bloquea una clave vacía (jugador nuevo)", function()
			local value, status = SaveData.acquire(nil, "srv-A", NOW)
			expect(status).toBe("ok")
			expect(value).toEqual({ _lock = { id = "srv-A", at = NOW } })
		end)

		it("conserva los datos y añade el bloqueo", function()
			local value = SaveData.acquire(stored(500), "srv-A", NOW) :: any
			expect(value.wallet.coins).toBe(500)
			expect(value._lock).toEqual({ id = "srv-A", at = NOW })
		end)

		it("no modifica la tabla original", function()
			local original = stored(500)
			SaveData.acquire(original, "srv-A", NOW)
			expect(original._lock).toBeNil()
		end)

		it("rechaza si otro servidor tiene un bloqueo vigente", function()
			local value, status = SaveData.acquire(stored(500, { id = "srv-B", at = NOW - 10 }), "srv-A", NOW)
			expect(status).toBe("locked")
			expect(value).toBeNil()
		end)

		it("se queda con un bloqueo caducado (el otro servidor se cayó)", function()
			local _, status = SaveData.acquire(stored(500, { id = "srv-B", at = NOW - EXPIRY - 1 }), "srv-A", NOW)
			expect(status).toBe("ok")
		end)

		it("acepta su propio bloqueo (reintento tras un fallo de red)", function()
			local _, status = SaveData.acquire(stored(500, { id = "srv-A", at = NOW - 10 }), "srv-A", NOW)
			expect(status).toBe("ok")
		end)
	end)

	describe("commit", function()
		local data: SaveData.Data = {
			version = SaveData.VERSION,
			wallet = { coins = 900, upgrades = 5, rebirths = 1 },
		}

		it("guarda los datos, actualiza lastSeen y renueva el bloqueo", function()
			local value, status =
				SaveData.commit(stored(500, { id = "srv-A", at = NOW - 200 }), "srv-A", NOW, data, false)
			expect(status).toBe("ok")
			expect(value).toEqual({
				version = SaveData.VERSION,
				wallet = { coins = 900, upgrades = 5, rebirths = 1 },
				lastSeen = NOW,
				_lock = { id = "srv-A", at = NOW },
			})
		end)

		it("al salir libera el bloqueo", function()
			local value = SaveData.commit(stored(500, { id = "srv-A", at = NOW }), "srv-A", NOW, data, true) :: any
			expect(value._lock).toBeNil()
			expect(value.wallet.coins).toBe(900)
		end)

		it("no escribe si otro servidor le quitó el bloqueo", function()
			local value, status = SaveData.commit(stored(500, { id = "srv-B", at = NOW }), "srv-A", NOW, data, false)
			expect(status).toBe("lost")
			expect(value).toBeNil()
		end)

		it("no escribe si el bloqueo desapareció", function()
			local _, status = SaveData.commit(stored(500), "srv-A", NOW, data, true)
			expect(status).toBe("lost")
		end)

		it("releaseOnly quita el bloqueo y conserva todo lo demás, también campos desconocidos", function()
			local newer =
				{ version = 99, wallet = { gems = 5 }, futureField = true, _lock = { id = "srv-A", at = NOW } }
			local value, status = SaveData.releaseOnly(newer, "srv-A")
			expect(status).toBe("ok")
			expect(value).toEqual({ version = 99, wallet = { gems = 5 }, futureField = true })
		end)

		it("releaseOnly no toca un bloqueo ajeno", function()
			local _, status = SaveData.releaseOnly(stored(1, { id = "srv-B", at = NOW }), "srv-A")
			expect(status).toBe("lost")
		end)

		it("lo guardado se vuelve a cargar igual", function()
			local value = SaveData.commit(stored(0, { id = "srv-A", at = NOW }), "srv-A", NOW, data, true)
			local loaded, status = SaveData.sanitize(value)
			expect(status).toBe("ok")
			expect(loaded).toEqual({ version = SaveData.VERSION, wallet = data.wallet, lastSeen = NOW })
		end)

		it("las mascotas se guardan y se vuelven a cargar igual", function()
			local withPets: SaveData.Data = {
				version = SaveData.VERSION,
				wallet = { coins = 1, upgrades = 0, rebirths = 0 },
				pets = { owned = { { id = 3, kind = "zorro" } }, equipped = { 3 }, nextId = 4, hatched = 3 },
			}
			local value = SaveData.commit(stored(0, { id = "srv-A", at = NOW }), "srv-A", NOW, withPets, true)
			local loaded = SaveData.sanitize(value) :: SaveData.Data
			expect(loaded.pets).toEqual(withPets.pets)
		end)

		it("las zonas se guardan y se vuelven a cargar igual", function()
			local withZones: SaveData.Data = {
				version = SaveData.VERSION,
				wallet = { coins = 1, upgrades = 0, rebirths = 0 },
				zones = { unlocked = { "bosque" } },
			}
			local value = SaveData.commit(stored(0, { id = "srv-A", at = NOW }), "srv-A", NOW, withZones, true)
			local loaded = SaveData.sanitize(value) :: SaveData.Data
			expect(loaded.zones).toEqual(withZones.zones)
		end)
	end)
end)

return {}
