--!strict
-- Poderes de las mascotas en Torres del Caos: cada especie da UNO mientras está equipada.
--   velocidad: corres más · salto: saltas más alto · suerte: probabilidad de un objeto extra en cada reparto
--   premio: más monedas al acabar la ronda · objeto: empiezas la ronda con ese objeto
--   vida: la primera vez que tocas la lava, tu mascota te devuelve a tu torre
-- Los de las 3 equipadas se suman, con un tope para que la ronda siga siendo justa.
-- Lógica pura (sin servicios de Roblox): la usan servidor y cliente y se testea con Lune.

local PetPowers = {}

export type PowerKind = "velocidad" | "salto" | "suerte" | "premio" | "objeto" | "vida"

export type Power = {
	kind: PowerKind,
	amount: number?, -- velocidad, salto, suerte y premio: 0.1 = +10 %
	item: string?, -- objeto: id del objeto de TowerRound
}

export type Totals = {
	speed: number,
	jump: number,
	luck: number,
	reward: number,
	revives: number,
	startItems: { string },
}

-- Topes de la suma de las 3 equipadas.
PetPowers.MAX_SPEED = 0.3
PetPowers.MAX_JUMP = 0.4
PetPowers.MAX_LUCK = 0.6
PetPowers.MAX_REWARD = 1
PetPowers.MAX_REVIVES = 1

PetPowers.BY_KIND = {
	-- Huevo Básico
	perro = { kind = "premio", amount = 0.1 },
	gato = { kind = "salto", amount = 0.1 },
	zorro = { kind = "velocidad", amount = 0.08 },
	buho = { kind = "suerte", amount = 0.15 },
	dragon = { kind = "vida" },
	-- Huevo de Hielo
	pinguino = { kind = "objeto", item = "bloques" },
	liebre = { kind = "salto", amount = 0.18 },
	golem_hielo = { kind = "objeto", item = "escudo" },
	dragon_hielo = { kind = "velocidad", amount = 0.15 },
	fenix_hielo = { kind = "vida" },
	-- Huevo del Bosque
	ciervo = { kind = "salto", amount = 0.12 },
	rana = { kind = "salto", amount = 0.2 },
	lobo = { kind = "velocidad", amount = 0.12 },
	mariposa = { kind = "suerte", amount = 0.25 },
	ent = { kind = "objeto", item = "plataforma" },
	-- Huevo de Lava
	salamandra = { kind = "premio", amount = 0.25 },
	golem = { kind = "objeto", item = "escudo" },
	fenix = { kind = "vida" },
	hidra = { kind = "suerte", amount = 0.35 },
	titan = { kind = "premio", amount = 0.6 },
	-- Huevo de la Tormenta
	libelula = { kind = "velocidad", amount = 0.1 },
	rana_trueno = { kind = "objeto", item = "bomba" },
	aguila = { kind = "salto", amount = 0.3 },
	dragon_rayo = { kind = "velocidad", amount = 0.18 },
	quimera = { kind = "suerte", amount = 0.5 },
	-- Pase de temporada
	zorro_estelar = { kind = "velocidad", amount = 0.14 },
	fenix_caos = { kind = "vida" },
} :: { [string]: Power }

local ICONS: { [PowerKind]: string } = {
	velocidad = "🏃",
	salto = "🦘",
	suerte = "🍀",
	premio = "💰",
	objeto = "🎁",
	vida = "❤️",
}

local ITEM_NAMES: { [string]: string } = {
	bloques = "Bloques extra",
	escudo = "Escudo",
	plataforma = "Plataforma",
	bomba = "Bomba",
	escalera = "Escalera",
	empujon = "Empujón",
}

function PetPowers.of(kindId: string): Power?
	return PetPowers.BY_KIND[kindId]
end

-- Texto corto para el panel: "🦘 +18 % salto".
function PetPowers.describe(kindId: string): string
	local power = PetPowers.BY_KIND[kindId]
	if power == nil then
		return ""
	end
	local icon = ICONS[power.kind]
	local percent = math.floor((power.amount or 0) * 100 + 0.5)
	if power.kind == "velocidad" then
		return `{icon} +{percent} % velocidad`
	elseif power.kind == "salto" then
		return `{icon} +{percent} % salto`
	elseif power.kind == "suerte" then
		return `{icon} {percent} % objeto extra`
	elseif power.kind == "premio" then
		return `{icon} +{percent} % premio`
	elseif power.kind == "objeto" then
		return `{icon} Empiezas con {ITEM_NAMES[power.item or ""] or "un objeto"}`
	end
	return `{icon} Segunda vida`
end

-- Suma de los poderes de las mascotas equipadas (tipos repetidos cuentan cada uno).
function PetPowers.total(kinds: { string }): Totals
	local totals: Totals = { speed = 0, jump = 0, luck = 0, reward = 0, revives = 0, startItems = {} }
	for _, kindId in kinds do
		local power = PetPowers.BY_KIND[kindId]
		if power then
			local amount = power.amount or 0
			if power.kind == "velocidad" then
				totals.speed += amount
			elseif power.kind == "salto" then
				totals.jump += amount
			elseif power.kind == "suerte" then
				totals.luck += amount
			elseif power.kind == "premio" then
				totals.reward += amount
			elseif power.kind == "vida" then
				totals.revives += 1
			elseif power.kind == "objeto" and power.item then
				table.insert(totals.startItems, power.item)
			end
		end
	end
	totals.speed = math.min(totals.speed, PetPowers.MAX_SPEED)
	totals.jump = math.min(totals.jump, PetPowers.MAX_JUMP)
	totals.luck = math.min(totals.luck, PetPowers.MAX_LUCK)
	totals.reward = math.min(totals.reward, PetPowers.MAX_REWARD)
	totals.revives = math.min(totals.revives, PetPowers.MAX_REVIVES)
	return totals
end

-- ¿Toca objeto extra en este reparto? `r` en [0, 1): determinista y testeable.
function PetPowers.luckyRoll(totals: Totals, r: number): boolean
	return r < totals.luck
end

-- Resumen de una línea para la barra de la ronda ("🏃+12% 🦘+20% ❤️").
function PetPowers.summary(totals: Totals): string
	local parts = {}
	local function add(icon: string, amount: number)
		if amount > 0 then
			table.insert(parts, `{icon}+{math.floor(amount * 100 + 0.5)}%`)
		end
	end
	add(ICONS.velocidad, totals.speed)
	add(ICONS.salto, totals.jump)
	add(ICONS.suerte, totals.luck)
	add(ICONS.premio, totals.reward)
	if #totals.startItems > 0 then
		table.insert(parts, `{ICONS.objeto}x{#totals.startItems}`)
	end
	if totals.revives > 0 then
		table.insert(parts, ICONS.vida)
	end
	return table.concat(parts, " ")
end

return PetPowers
