-- ============================================================
-- MathUtils.lua  (ModuleScript)
-- Place inside: ReplicatedStorage > StarFox > MathUtils
-- ============================================================
-- Provides the fast inverse square root from Quake 3 Arena,
-- adapted for Luau using buffer bit manipulation + Newton's
-- method for improved accuracy.
-- Since this is used for graphics (vector normalisation,
-- lighting), we leave the result as 1/sqrt(x) — do NOT invert.
-- ============================================================

local MathUtils = {}

-- ── Fast Inverse Square Root ─────────────────────────────────
-- Quake 3 magic constant: 0x5F3759DF
-- We use Roblox's `buffer` library to reinterpret float bits.
-- Steps:
--   1. Write the float into a 4-byte buffer
--   2. Read it back as an integer (bit hack)
--   3. Subtract half the exponent  →  first approximation
--   4. Two Newton-Raphson iterations for accuracy
-- ─────────────────────────────────────────────────────────────
function MathUtils.fastInvSqrt(x: number): number

	-- Guard: avoid NaN / negative input
	if x <= 0 then
		return 0
	end

	-- Allocate a 4-byte reusable buffer (float32 = 4 bytes)
	local buf = buffer.create(4)

	-- Step 1 – store x as a 32-bit float
	buffer.writef32(buf, 0, x)

	-- Step 2 – read those same bytes as an unsigned 32-bit int
	local i = buffer.readu32(buf, 0)

	-- Step 3 – Quake 3 magic: bit-shift right by 1, subtract from magic constant
	-- This gives a surprisingly close first approximation of 1/sqrt(x)
	i = 0x5F3759DF - bit32.rshift(i, 1)

	-- Step 4 – write the hacked integer back as a float so we can do math on it
	buffer.writeu32(buf, 0, i)
	local y = buffer.readf32(buf, 0)

	-- Step 5 – Newton-Raphson iteration #1
	-- Formula:  y = y * (1.5 - (x * 0.5 * y * y))
	local halfX = x * 0.5
	y = y * (1.5 - (halfX * y * y))

	-- Step 6 – Newton-Raphson iteration #2  (extra accuracy for graphics)
	y = y * (1.5 - (halfX * y * y))

	-- Return 1/sqrt(x) — kept as inverse because we use it for
	-- normalising vectors and lighting (graphics path).
	return y
end

-- ── normaliseVector3 ─────────────────────────────────────────
-- Normalise a Vector3 using fastInvSqrt so the result is a
-- unit vector pointing in the same direction.
-- Used by the camera, laser direction, and enemy AI.
-- ─────────────────────────────────────────────────────────────
function MathUtils.normaliseV3(v: Vector3): Vector3

	-- Calculate squared magnitude: x²+y²+z²
	local sqMag = v.X * v.X + v.Y * v.Y + v.Z * v.Z

	-- Get 1/|v| via fast inverse square root
	local invLen = MathUtils.fastInvSqrt(sqMag)

	-- Multiply each component by 1/|v| to get the unit vector
	return Vector3.new(v.X * invLen, v.Y * invLen, v.Z * invLen)
end

-- ── dot ──────────────────────────────────────────────────────
-- Dot product of two Vector3s.  Used for angle checks and
-- lighting calculations.
-- ─────────────────────────────────────────────────────────────
function MathUtils.dot(a: Vector3, b: Vector3): number
	return a.X * b.X + a.Y * b.Y + a.Z * b.Z
end

-- ── clamp ────────────────────────────────────────────────────
-- Clamp a number between min and max.
-- ─────────────────────────────────────────────────────────────
function MathUtils.clamp(val: number, min: number, max: number): number
	if val < min then return min end
	if val > max then return max end
	return val
end

-- ── lerp ─────────────────────────────────────────────────────
-- Linear interpolation between a and b by factor t ∈ [0,1]
-- ─────────────────────────────────────────────────────────────
function MathUtils.lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

return MathUtils