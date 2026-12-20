--!strict
-- Mini framework de tests sin dependencias: describe / it / expect.

local Test = {}

type Result = { name: string, ok: boolean, err: string? }

local results: { Result } = {}
local prefix: { string } = {}

function Test.describe(name: string, fn: () -> ())
	table.insert(prefix, name)
	fn()
	table.remove(prefix)
end

function Test.it(name: string, fn: () -> ())
	local fullName = table.concat(prefix, " > ") .. " > " .. name
	local ok, err = pcall(fn)
	table.insert(results, { name = fullName, ok = ok, err = if ok then nil else tostring(err) })
end

local function deepEqual(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for k, v in a do
		if not deepEqual(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function show(v: any): string
	if type(v) ~= "table" then
		return tostring(v)
	end
	local parts = {}
	for k, val in v do
		table.insert(parts, `{k}={show(val)}`)
	end
	table.sort(parts)
	return "{" .. table.concat(parts, ", ") .. "}"
end

function Test.expect(actual: any)
	local e = {}

	function e.toBe(expected: any)
		if actual ~= expected then
			error(`se esperaba {show(expected)}, se obtuvo {show(actual)}`, 2)
		end
	end

	function e.toEqual(expected: any)
		if not deepEqual(actual, expected) then
			error(`se esperaba {show(expected)}, se obtuvo {show(actual)}`, 2)
		end
	end

	function e.toBeNil()
		if actual ~= nil then
			error(`se esperaba nil, se obtuvo {show(actual)}`, 2)
		end
	end

	function e.toThrow()
		local ok = pcall(actual)
		if ok then
			error("se esperaba que lanzara un error", 2)
		end
	end

	return e
end

-- Imprime el resumen y devuelve el número de fallos.
function Test.report(): number
	local failed = 0
	for _, r in results do
		if r.ok then
			print(`  ✓ {r.name}`)
		else
			failed += 1
			print(`  ✗ {r.name}\n      {r.err}`)
		end
	end
	print(`\n{#results - failed} pasados, {failed} fallidos, {#results} en total`)
	return failed
end

return Test
