--!strict
-- Ejecuta todos los tests:  lune run tests/run.luau
local fs = require("@lune/fs")
local process = require("@lune/process")

local Test = require("./lib/Test")

-- Registra aquí cada archivo *.spec.luau nuevo.
local SPECS = {
	"Economy.spec.luau",
	"Simulate.spec.luau",
	"SaveData.spec.luau",
	"Shop.spec.luau",
	"Pets.spec.luau",
	"PetFollow.spec.luau",
	"TowerRound.spec.luau",
	"CoreSurvival.spec.luau",
	"ChaosEvents.spec.luau",
	"Progression.spec.luau",
	"MovementRules.spec.luau",
	"Tutorial.spec.luau",
	"Monetization.spec.luau",
	"Social.spec.luau",
	"Quests.spec.luau",
	"TowerBots.spec.luau",
	"CoinShop.spec.luau",
	"Settings.spec.luau",
	"Eruption.spec.luau",
	"Eggs.spec.luau",
	"Unlocks.spec.luau",
	"CreatureMotion.spec.luau",
	"GhostVote.spec.luau",
	"SeasonPass.spec.luau",
	"ScreenFit.spec.luau",
	"TowerMaps.spec.luau",
}
require("./Economy.spec")
require("./Simulate.spec")
require("./SaveData.spec")
require("./Shop.spec")
require("./Pets.spec")
require("./PetFollow.spec")
require("./TowerRound.spec")
require("./CoreSurvival.spec")
require("./ChaosEvents.spec")
require("./Progression.spec")
require("./MovementRules.spec")
require("./Tutorial.spec")
require("./Monetization.spec")
require("./Social.spec")
require("./Quests.spec")
require("./TowerBots.spec")
require("./CoinShop.spec")
require("./Settings.spec")
require("./Eruption.spec")
require("./Eggs.spec")
require("./Unlocks.spec")
require("./CreatureMotion.spec")
require("./GhostVote.spec")
require("./SeasonPass.spec")
require("./ScreenFit.spec")
require("./TowerMaps.spec")

-- Si alguien crea un spec y olvida registrarlo, el CI falla en vez de saltárselo.
local registered = {}
for _, name in SPECS do
	registered[name] = true
end
local missing = {}
for _, name in fs.readDir("tests") do
	if string.match(name, "%.spec%.luau$") and not registered[name] then
		table.insert(missing, name)
	end
end

local failed = Test.report()

if #missing > 0 then
	print(`\nSpecs sin registrar en tests/run.luau: {table.concat(missing, ", ")}`)
	failed += #missing
end

process.exit(if failed > 0 then 1 else 0)
