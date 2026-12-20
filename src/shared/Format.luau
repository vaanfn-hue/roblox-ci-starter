--!strict
-- Formato de números grandes para la interfaz: 1234 → "1.23K", 2500000 → "2.5M".

local Format = {}

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi" }

local function trimZeros(s: string): string
	if string.find(s, ".", 1, true) then
		s = string.gsub(s, "0+$", "")
		s = string.gsub(s, "%.$", "")
	end
	return s
end

local function withDecimals(value: number): string
	local pattern = if value < 10 then "%.2f" elseif value < 100 then "%.1f" else "%.0f"
	return trimZeros(string.format(pattern, value))
end

function Format.number(n: number): string
	if n ~= n then
		return "0"
	end
	if n < 0 then
		return "-" .. Format.number(-n)
	end
	if n == math.huge then
		return "∞"
	end
	if n < 1000 then
		return tostring(math.floor(n))
	end

	local value, index = n, 1
	while value >= 1000 and index < #SUFFIXES do
		value /= 1000
		index += 1
	end
	if value >= 1000 then
		return string.format("%.2e", n) -- más allá del último sufijo
	end

	local text = withDecimals(value)
	-- El redondeo puede dar "1000K": en ese caso pasa al siguiente sufijo ("1M").
	if tonumber(text) :: number >= 1000 and index < #SUFFIXES then
		value /= 1000
		index += 1
		text = withDecimals(value)
	end
	return text .. SUFFIXES[index]
end

-- Número pequeño con decimales, sin ceros sobrantes: 1.5 → "1.5", 2 → "2", 1.255 → "1.25".
-- Para multiplicadores; para cantidades grandes usa Format.number.
function Format.decimal(n: number, maxDecimals: number): string
	if n ~= n then
		return "0"
	end
	local factor = 10 ^ maxDecimals
	local truncated = math.floor(n * factor + 1e-9) / factor
	return trimZeros(string.format(`%.{maxDecimals}f`, truncated))
end

return Format
