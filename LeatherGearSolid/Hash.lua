local _, ns = ...

-- SHA-256. A wishlist is sealed with it before anyone may see it: the guild is told the hash only, and the
-- list shown later has to give that same hash, so it cannot be changed in between.

local band, bxor
if bit and bit.band and bit.bxor then
	-- Whatever the game's own gives for the top bit, the sum below needs it as a plain number
	band = function(a, b) return bit.band(a, b) % 4294967296 end
	bxor = function(a, b, c)
		local x = bit.bxor(a, b)
		if c then x = bit.bxor(x, c) end
		return x % 4294967296
	end
else
	local function Each(a, b, differ)
		local out, place = 0, 1
		for _ = 1, 32 do
			local x, y = a % 2, b % 2
			if (differ and x ~= y) or (not differ and x + y == 2) then out = out + place end
			a, b, place = (a - x) / 2, (b - y) / 2, place * 2
		end
		return out
	end
	band = function(a, b) return Each(a, b, false) end
	bxor = function(a, b, c)
		local x = Each(a, b, true)
		if c then x = Each(x, c, true) end
		return x
	end
end

local function Rotate(x, n)
	local low = x % 2 ^ n
	return (x - low) / 2 ^ n + low * 2 ^ (32 - n)
end

local function Shift(x, n)
	return (x - x % 2 ^ n) / 2 ^ n
end

local K = {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

function ns.Hash(text)
	local h = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 }
	local bits = #text * 8
	text = text .. "\128" .. ("\0"):rep((55 - #text) % 64)
		.. string.char(0, 0, 0, 0, Shift(bits, 24) % 256, Shift(bits, 16) % 256, Shift(bits, 8) % 256, bits % 256)
	local w = {}
	for block = 1, #text, 64 do
		for i = 0, 15 do
			local a, b, c, d = text:byte(block + i * 4, block + i * 4 + 3)
			w[i + 1] = ((a * 256 + b) * 256 + c) * 256 + d
		end
		for i = 17, 64 do
			local x, y = w[i - 15], w[i - 2]
			local s0 = bxor(Rotate(x, 7), Rotate(x, 18), Shift(x, 3))
			local s1 = bxor(Rotate(y, 17), Rotate(y, 19), Shift(y, 10))
			w[i] = (w[i - 16] + s0 + w[i - 7] + s1) % 4294967296
		end
		local a, b, c, d, e, f, g, hh = h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8]
		for i = 1, 64 do
			local s1 = bxor(Rotate(e, 6), Rotate(e, 11), Rotate(e, 25))
			local ch = bxor(band(e, f), band(4294967295 - e, g))
			local t1 = (hh + s1 + ch + K[i] + w[i]) % 4294967296
			local s0 = bxor(Rotate(a, 2), Rotate(a, 13), Rotate(a, 22))
			local maj = bxor(band(a, b), band(a, c), band(b, c))
			local t2 = (s0 + maj) % 4294967296
			hh, g, f, e, d, c, b, a = g, f, e, (d + t1) % 4294967296, c, b, a, (t1 + t2) % 4294967296
		end
		h[1], h[2], h[3], h[4] = (h[1] + a) % 4294967296, (h[2] + b) % 4294967296, (h[3] + c) % 4294967296, (h[4] + d) % 4294967296
		h[5], h[6], h[7], h[8] = (h[5] + e) % 4294967296, (h[6] + f) % 4294967296, (h[7] + g) % 4294967296, (h[8] + hh) % 4294967296
	end
	return ("%08x%08x%08x%08x%08x%08x%08x%08x"):format(h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8])
end
