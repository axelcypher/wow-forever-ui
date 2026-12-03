-- Ersatz für C_EncodingUtil in Offline-Tests (Lua 5.1 bis 5.4, ohne Bit-Operatoren): Base64 dekodieren und
-- zlib-Daten entpacken (RFC 1950/1951, ohne Prüfsumme). Nur für tools/tests, nicht Teil eines Addons.
-- Langsam, aber klein: genug, um einzelne Cluster der Gehkarten (ForeverUI_Navi_Nav/Nav) zu dekodieren.

local byte, char, concat = string.byte, string.char, table.concat
local unpack = table.unpack or unpack

local B64 = {}
do
	local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	for i = 1, 64 do
		B64[byte(alphabet, i)] = i - 1
	end
end

local function DecodeBase64(text)
	local out, n = {}, 0
	local acc, bits = 0, 0
	for i = 1, #text do
		local v = B64[byte(text, i)]
		if v then
			acc, bits = acc * 64 + v, bits + 6
			if bits >= 8 then
				bits = bits - 8
				local p = 2 ^ bits
				local b = math.floor(acc / p)
				acc = acc - b * p
				n = n + 1
				out[n] = b
			end
		end
	end
	local parts = {}
	for i = 1, n, 4096 do
		parts[#parts + 1] = char(unpack(out, i, math.min(n, i + 4095)))
	end
	return concat(parts)
end

local POW = {}
for i = 0, 31 do
	POW[i] = 2 ^ i
end

local LBASE = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163,
	195, 227, 258 }
local LEXT = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 }
local DBASE = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049,
	3073, 4097, 6145, 8193, 12289, 16385, 24577 }
local DEXT = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 }
local ORDER = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }

-- Kanonischer Huffman-Code wie in zlibs puff.c: Anzahl je Länge und Symbole nach Code sortiert
local function Huffman(lengths, count)
	local counts, offs, symbols = {}, {}, {}
	for len = 0, 15 do
		counts[len] = 0
	end
	for s = 0, count - 1 do
		local len = lengths[s] or 0
		counts[len] = counts[len] + 1
	end
	offs[1] = 0
	for len = 1, 14 do
		offs[len + 1] = offs[len] + counts[len]
	end
	for s = 0, count - 1 do
		local len = lengths[s] or 0
		if len ~= 0 then
			symbols[offs[len]] = s
			offs[len] = offs[len] + 1
		end
	end
	return { counts = counts, symbols = symbols }
end

local function Inflate(data, pos)
	local out, n = {}, 0
	local buf, cnt = 0, 0
	local function need(bits)
		while cnt < bits do
			local b = byte(data, pos)
			if not b then
				error("zlib: data ends early")
			end
			pos = pos + 1
			buf = buf + b * POW[cnt]
			cnt = cnt + 8
		end
	end
	local function bits(k)
		if k == 0 then
			return 0
		end
		need(k)
		local p = POW[k]
		local v = buf % p
		buf = (buf - v) / p
		cnt = cnt - k
		return v
	end
	local function decode(h)
		local code, first, index = 0, 0, 0
		local counts, symbols = h.counts, h.symbols
		for len = 1, 15 do
			code = code + bits(1)
			local c = counts[len]
			if code - c < first then
				return symbols[index + code - first]
			end
			index, first = index + c, (first + c) * 2
			code = code * 2
		end
		error("zlib: bad code")
	end
	local fixedL, fixedD
	repeat
		local final = bits(1)
		local kind = bits(2)
		if kind == 0 then
			buf, cnt = 0, 0 -- auf Bytegrenze
			local a, b = byte(data, pos, pos + 1)
			local len = a + b * 256
			pos = pos + 4
			for i = 0, len - 1 do
				n = n + 1
				out[n] = byte(data, pos + i)
			end
			pos = pos + len
		else
			local lit, dist
			if kind == 1 then
				if not fixedL then
					local l = {}
					for s = 0, 143 do l[s] = 8 end
					for s = 144, 255 do l[s] = 9 end
					for s = 256, 279 do l[s] = 7 end
					for s = 280, 287 do l[s] = 8 end
					fixedL = Huffman(l, 288)
					local d = {}
					for s = 0, 29 do d[s] = 5 end
					fixedD = Huffman(d, 30)
				end
				lit, dist = fixedL, fixedD
			elseif kind == 2 then
				local nlen, ndist, ncode = bits(5) + 257, bits(5) + 1, bits(4) + 4
				local lengths = {}
				for i = 1, 19 do
					lengths[ORDER[i]] = i <= ncode and bits(3) or 0
				end
				local codes = Huffman(lengths, 19)
				local all, index = {}, 0
				while index < nlen + ndist do
					local sym = decode(codes)
					if sym < 16 then
						all[index], index = sym, index + 1
					else
						local value, rep = 0, 0
						if sym == 16 then
							value, rep = all[index - 1], 3 + bits(2)
						elseif sym == 17 then
							rep = 3 + bits(3)
						else
							rep = 11 + bits(7)
						end
						for _ = 1, rep do
							all[index], index = value, index + 1
						end
					end
				end
				local l, d = {}, {}
				for s = 0, nlen - 1 do l[s] = all[s] end
				for s = 0, ndist - 1 do d[s] = all[nlen + s] end
				lit, dist = Huffman(l, nlen), Huffman(d, ndist)
			else
				error("zlib: bad block type")
			end
			while true do
				local sym = decode(lit)
				if sym < 256 then
					n = n + 1
					out[n] = sym
				elseif sym == 256 then
					break
				else
					sym = sym - 257
					local len = LBASE[sym + 1] + bits(LEXT[sym + 1])
					local ds = decode(dist)
					local back = DBASE[ds + 1] + bits(DEXT[ds + 1])
					for _ = 1, len do
						n = n + 1
						out[n] = out[n - back]
					end
				end
			end
		end
	until final == 1
	local parts = {}
	for i = 1, n, 4096 do
		parts[#parts + 1] = char(unpack(out, i, math.min(n, i + 4095)))
	end
	return concat(parts)
end

-- zlib: 2 Byte Kopf, Deflate-Daten, 4 Byte Adler-32 (nicht geprüft)
local function DecompressString(data)
	return Inflate(data, 3)
end

return {
	DecodeBase64 = DecodeBase64,
	DecompressString = DecompressString,
}
