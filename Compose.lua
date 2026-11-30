--!strict
--!native
--!optimize 2

--[=[
	A modifier pipeline: a base value of type T plus an ordered list of
	(T) -> T modifiers, composed lazily on every :Get().

	https://github.com/rT0mmy/Compose

	@class Composition<T>
]=]

export type Modifier<T> = (value: T) -> T

export type Composition<T> = {
	SetValue: (self: Composition<T>, value: T) -> (),
	GetValue: (self: Composition<T>) -> T,

	Modifier: (self: Composition<T>, modifier: Modifier<T>, priority: number?) -> () -> (),
	SetModifier: (self: Composition<T>, key: string, modifier: Modifier<T>, priority: number?) -> () -> (),
	HasModifier: (self: Composition<T>, key: string) -> boolean,
	RemoveModifier: (self: Composition<T>, modifierOrKey: Modifier<T> | string) -> boolean,
	ClearModifiers: (self: Composition<T>) -> (),

	Get: (self: Composition<T>) -> T,
}

-- _modifiers, _priorities and _ids are parallel arrays, sorted by ascending
-- priority. An id is the entry's key, or a unique table for unkeyed entries.
type State<T> = {
	_value: T,
	_modifiers: { Modifier<T> },
	_priorities: { number },
	_ids: { unknown },
}

local DEFAULT_PRIORITY = 0

local EMPTY: { any } = table.freeze({})

local function insertEntry<T>(self: State<T>, modifier: Modifier<T>, priority: number, id: unknown)
	local priorities = self._priorities

	-- Insert after every existing modifier with priority <= priority, keeping the sort stable.
	local index = #priorities + 1
	while index > 1 and priorities[index - 1] > priority do
		index -= 1
	end

	local newModifiers = table.clone(self._modifiers)
	local newPriorities = table.clone(priorities)
	local newIds = table.clone(self._ids)
	table.insert(newModifiers, index, modifier)
	table.insert(newPriorities, index, priority)
	table.insert(newIds, index, id)
	self._modifiers = newModifiers
	self._priorities = newPriorities
	self._ids = newIds
end

local function removeEntry<T>(self: State<T>, index: number)
	if #self._modifiers == 1 then
		self._modifiers = EMPTY
		self._priorities = EMPTY
		self._ids = EMPTY
		return
	end

	local newModifiers = table.clone(self._modifiers)
	local newPriorities = table.clone(self._priorities)
	local newIds = table.clone(self._ids)
	table.remove(newModifiers, index)
	table.remove(newPriorities, index)
	table.remove(newIds, index)
	self._modifiers = newModifiers
	self._priorities = newPriorities
	self._ids = newIds
end

local Class = {}
Class.__index = Class

--[=[
	Sets the base value.
]=]
function Class.SetValue<T>(self: State<T>, value: T)
	self._value = value
end

--[=[
	Returns the base value, without modifiers applied.
]=]
function Class.GetValue<T>(self: State<T>): T
	return self._value
end

--[=[
	Adds a modifier to the pipeline. Lower priorities run first; modifiers
	with equal priority run in insertion order.

	@param priority Defaults to 0.
	@return A function that removes this modifier. Safe to call more than once.
]=]
function Class.Modifier<T>(self: State<T>, modifier: Modifier<T>, priority: number?): () -> ()
	local id = {}
	insertEntry(self, modifier, priority or DEFAULT_PRIORITY, id)

	return function()
		local index = table.find(self._ids, id)
		if index ~= nil then
			removeEntry(self, index)
		end
	end
end

--[=[
	Adds a modifier under a key, replacing any modifier already using that key.
	The replacement takes the new priority's position in the pipeline.

	@param priority Defaults to 0.
	@return A function that removes this modifier. Does nothing if the key has
	since been given a different modifier. Safe to call more than once.
]=]
function Class.SetModifier<T>(self: State<T>, key: string, modifier: Modifier<T>, priority: number?): () -> ()
	local existing = table.find(self._ids, key)
	if existing ~= nil then
		removeEntry(self, existing)
	end
	insertEntry(self, modifier, priority or DEFAULT_PRIORITY, key)

	return function()
		local index = table.find(self._ids, key)
		if index ~= nil and self._modifiers[index] == modifier then
			removeEntry(self, index)
		end
	end
end

--[=[
	Returns whether a modifier is registered under the key.
]=]
function Class.HasModifier<T>(self: State<T>, key: string): boolean
	return table.find(self._ids, key) ~= nil
end

--[=[
	Removes the modifier registered under a key, or the first occurrence of a
	modifier function.

	@return Whether anything was removed.
]=]
function Class.RemoveModifier<T>(self: State<T>, modifierOrKey: Modifier<T> | string): boolean
	local index = if type(modifierOrKey) == "string"
		then table.find(self._ids, modifierOrKey)
		else table.find(self._modifiers, modifierOrKey)

	if index == nil then
		return false
	end

	removeEntry(self, index)
	return true
end

--[=[
	Removes every modifier.
]=]
function Class.ClearModifiers<T>(self: State<T>)
	self._modifiers = EMPTY
	self._priorities = EMPTY
	self._ids = EMPTY
end

--[=[
	Returns the base value passed through every modifier, in priority order.
]=]
function Class.Get<T>(self: State<T>): T
	local value = self._value
	local modifiers = self._modifiers

	for i = 1, #modifiers do
		value = modifiers[i](value)
	end

	return value
end

table.freeze(Class)

--[=[
	Creates a new composition with the given base value.
]=]
local function Compose<T>(value: T): Composition<T>
	local state: State<T> = {
		_value = value,
		_modifiers = EMPTY,
		_priorities = EMPTY,
		_ids = EMPTY,
	}
	return (setmetatable(state, Class) :: any) :: Composition<T>
end

return Compose
