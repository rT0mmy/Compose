--!strict

-- Run with: lune run tests/run

local Compose = require("../Compose")

local passed, failed = 0, 0

local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		passed += 1
		print(`  ok    {name}`)
	else
		failed += 1
		print(`  FAIL  {name}\n        {err}`)
	end
end

local function expectEqual(actual: any, expected: any)
	if actual ~= expected then
		error(`expected {tostring(expected)}, got {tostring(actual)}`, 2)
	end
end

local function double(v: number): number
	return v * 2
end

local function addOne(v: number): number
	return v + 1
end

print("Compose")

test("Get returns the base value with no modifiers", function()
	expectEqual(Compose(5):Get(), 5)
end)

test("SetValue and GetValue round-trip without applying modifiers", function()
	local c = Compose(1)
	c:Modifier(double)
	c:SetValue(10)
	expectEqual(c:GetValue(), 10)
	expectEqual(c:Get(), 20)
end)

test("modifiers apply in insertion order", function()
	local c = Compose(3)
	c:Modifier(double)
	c:Modifier(addOne)
	expectEqual(c:Get(), 7) -- (3 * 2) + 1
end)

test("modifiers read external state on every Get", function()
	local on = false
	local c = Compose(10)
	c:Modifier(function(v: number): number
		return if on then v * 3 else v
	end)
	expectEqual(c:Get(), 10)
	on = true
	expectEqual(c:Get(), 30)
end)

test("works with non-numeric types", function()
	local c = Compose("Hello")
	c:Modifier(function(s: string): string
		return `{s} world`
	end)
	expectEqual(c:Get(), "Hello world")
end)

test("lower priority runs first regardless of insertion order", function()
	local c = Compose(3)
	c:Modifier(double, 10)
	c:Modifier(addOne, -10)
	expectEqual(c:Get(), 8) -- (3 + 1) * 2
end)

test("equal priorities keep insertion order", function()
	local log = {}
	local c = Compose(0)
	for i = 1, 5 do
		c:Modifier(function(v: number): number
			table.insert(log, i)
			return v
		end, 1)
	end
	c:Get()
	expectEqual(table.concat(log, ","), "1,2,3,4,5")
end)

test("default priority is 0", function()
	local c = Compose(3)
	c:Modifier(double, 1)
	c:Modifier(addOne) -- priority 0, runs before double
	c:Modifier(function(v: number): number
		return v - 100
	end, -1)
	expectEqual(c:Get(), -192) -- ((3 - 100) + 1) * 2
end)

test("remover removes the modifier", function()
	local c = Compose(3)
	local remove = c:Modifier(double)
	remove()
	expectEqual(c:Get(), 3)
end)

test("remover is safe to call more than once", function()
	local c = Compose(3)
	c:Modifier(double)
	local remove = c:Modifier(double)
	remove()
	remove()
	expectEqual(c:Get(), 6) -- the other double is still there
end)

test("removing keeps the remaining order and priorities", function()
	local c = Compose(3)
	c:Modifier(double, 5)
	local remove = c:Modifier(function(v: number): number
		return v * 100
	end, 0)
	c:Modifier(addOne, -5)
	remove()
	expectEqual(c:Get(), 8) -- (3 + 1) * 2
	c:Modifier(function(v: number): number
		return v - 1
	end, 10)
	expectEqual(c:Get(), 7)
end)

test("RemoveModifier returns whether the modifier was found", function()
	local c = Compose(3)
	c:Modifier(double)
	expectEqual(c:RemoveModifier(addOne), false)
	expectEqual(c:RemoveModifier(double), true)
	expectEqual(c:RemoveModifier(double), false)
	expectEqual(c:Get(), 3)
end)

test("ClearModifiers removes everything and the composition stays usable", function()
	local c = Compose(3)
	c:Modifier(double)
	c:Modifier(addOne)
	c:ClearModifiers()
	expectEqual(c:Get(), 3)
	c:Modifier(addOne)
	expectEqual(c:Get(), 4)
end)

test("a modifier removing itself during Get still finishes that pass", function()
	local c = Compose(1)
	local remove: () -> ()
	remove = c:Modifier(function(v: number): number
		remove()
		return v * 10
	end)
	c:Modifier(addOne)
	expectEqual(c:Get(), 11) -- this pass still runs both
	expectEqual(c:Get(), 2) -- next pass no longer has it
end)

test("a modifier added during Get takes effect on the next pass", function()
	local c = Compose(1)
	local added = false
	c:Modifier(function(v: number): number
		if not added then
			added = true
			c:Modifier(double)
		end
		return v
	end)
	expectEqual(c:Get(), 1)
	expectEqual(c:Get(), 2)
end)

test("compositions do not share modifiers", function()
	local a = Compose(1)
	local b = Compose(1)
	a:Modifier(double)
	expectEqual(a:Get(), 2)
	expectEqual(b:Get(), 1)
end)

test("a remover only removes its own entry when a function is added twice", function()
	local c = Compose(1)
	c:Modifier(double, -1)
	local removeSecond = c:Modifier(double, 1)
	c:Modifier(addOne, 0)
	removeSecond()
	expectEqual(c:Get(), 3) -- (1 * 2) + 1, the priority -1 double survives
end)

test("SetModifier adds a keyed modifier", function()
	local c = Compose(3)
	c:SetModifier("Boost", double)
	expectEqual(c:HasModifier("Boost"), true)
	expectEqual(c:HasModifier("Zoom"), false)
	expectEqual(c:Get(), 6)
end)

test("SetModifier with an existing key replaces instead of stacking", function()
	local c = Compose(3)
	c:SetModifier("Boost", double)
	c:SetModifier("Boost", double)
	expectEqual(c:Get(), 6)
	c:SetModifier("Boost", addOne)
	expectEqual(c:Get(), 4)
end)

test("a replaced keyed modifier moves to its new priority", function()
	local c = Compose(3)
	c:SetModifier("Bonus", addOne, 10)
	c:Modifier(double, 0)
	expectEqual(c:Get(), 7) -- (3 * 2) + 1
	c:SetModifier("Bonus", addOne, -10)
	expectEqual(c:Get(), 8) -- (3 + 1) * 2
end)

test("RemoveModifier accepts a key", function()
	local c = Compose(3)
	c:SetModifier("Boost", double)
	expectEqual(c:RemoveModifier("Boost"), true)
	expectEqual(c:RemoveModifier("Boost"), false)
	expectEqual(c:HasModifier("Boost"), false)
	expectEqual(c:Get(), 3)
end)

test("a stale keyed remover does not remove the replacement", function()
	local c = Compose(3)
	local removeOld = c:SetModifier("Boost", double)
	c:SetModifier("Boost", addOne)
	removeOld()
	expectEqual(c:HasModifier("Boost"), true)
	expectEqual(c:Get(), 4)
end)

test("a keyed remover removes its own modifier and is safe to call twice", function()
	local c = Compose(3)
	local remove = c:SetModifier("Boost", double)
	remove()
	remove()
	expectEqual(c:HasModifier("Boost"), false)
	expectEqual(c:Get(), 3)
end)

test("ClearModifiers removes keyed modifiers too", function()
	local c = Compose(3)
	c:SetModifier("Boost", double)
	c:ClearModifiers()
	expectEqual(c:HasModifier("Boost"), false)
	c:SetModifier("Boost", addOne)
	expectEqual(c:Get(), 4)
end)

print(`\n{passed} passed, {failed} failed`)

if failed > 0 then
	error(`{failed} test(s) failed`, 0)
end
