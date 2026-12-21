--!strict
--[=[
	@class ScoredActionPicker
]=]

local require = require(script.Parent.loader).load(script)

local BaseObject = require("BaseObject")
local Maid = require("Maid")
local ScoredAction = require("ScoredAction")
local ValueObject = require("ValueObject")

local MAX_ACTION_LIST_SIZE_BEFORE_WARN = 25

local ScoredActionPicker = setmetatable({}, BaseObject)
ScoredActionPicker.ClassName = "ScoredActionPicker"
ScoredActionPicker.__index = ScoredActionPicker

export type ScoredActionPicker =
	typeof(setmetatable(
		{} :: {
			_actionSet: { [ScoredAction.ScoredAction]: boolean },
			_currentPreferred: ValueObject.ValueObject<ScoredAction.ScoredAction?>,
			_isOverActionListWarnLimit: boolean,
		},
		{} :: typeof({ __index = ScoredActionPicker })
	))
	& BaseObject.BaseObject

function ScoredActionPicker.new()
	local self: ScoredActionPicker = setmetatable(BaseObject.new() :: any, ScoredActionPicker)

	self._actionSet = {}
	self._currentPreferred = self._maid:Add(ValueObject.new())
	self._isOverActionListWarnLimit = false

	self._maid:GiveTask(self._currentPreferred.Changed:Connect(function(new, _)
		local maid = Maid.new()

		if new and new.Destroy and self.Destroy then
			maid:GiveTask(new:PushPreferred())
		end

		self._maid._current = maid
	end))

	return self
end

function ScoredActionPicker.Update(self: ScoredActionPicker): ()
	local actionList: { ScoredAction.ScoredAction } = {}
	for action: any, _ in self._actionSet do
		if not action.Destroy then
			warn("[ScoredActionPicker] - Action is destroyed. Should have been removed.")
			continue
		end

		if action:IsEnabled() then
			table.insert(actionList, action)
		end
	end

	table.sort(actionList, function(a, b)
		if a._score == b._score then
			-- Older objects have preference in ties
			return a._createdTimeStamp < b._createdTimeStamp
		else
			return a._score > b._score
		end
	end)

	local isOverLimit = #actionList > MAX_ACTION_LIST_SIZE_BEFORE_WARN
	if isOverLimit and not self._isOverActionListWarnLimit then
		self:_warnActionListSize(#actionList)
	end
	self._isOverActionListWarnLimit = isOverLimit

	local preferred: ScoredAction.ScoredAction? = nil
	for _, action: any in actionList do
		preferred = self:_tryGetValidPreferredAction(action)
		if preferred then
			break
		end
	end

	self._currentPreferred.Value = preferred
end

function ScoredActionPicker._warnActionListSize(_self: ScoredActionPicker, size: number): ()
	warn(
		string.format(
			"[ScoredActionPicker.Update] - Action list has size of %d/%d",
			size,
			MAX_ACTION_LIST_SIZE_BEFORE_WARN
		)
	)
end

function ScoredActionPicker._tryGetValidPreferredAction(
	_self: ScoredActionPicker,
	action: ScoredAction.ScoredAction
): ScoredAction.ScoredAction?
	if not action then
		return nil
	end

	if not action.Destroy then
		warn("[ScoredActionPicker] - Action is destroyed. Should have been removed.")
		return nil
	end

	if action:GetScore() == -math.huge then
		return nil
	end

	return action
end

function ScoredActionPicker.AddAction(self: ScoredActionPicker, action: ScoredAction.ScoredAction): ()
	assert(type(action) == "table", "Bad action")

	if self._actionSet[action] then
		return
	end

	local maid = Maid.new()
	maid:GiveTask(action.EnabledChanged:Connect(function()
		self:Update()
	end))

	self._maid[action] = maid
	self._actionSet[action] = true
	self:Update()
end

function ScoredActionPicker.RemoveAction(self: ScoredActionPicker, action: ScoredAction.ScoredAction): ()
	assert(type(action) == "table", "Bad action")

	if self._currentPreferred.Value == action then
		self._currentPreferred.Value = nil
	end

	self._maid[action] = nil
	self._actionSet[action] = nil
	self:Update()
end

function ScoredActionPicker.HasActions(self: ScoredActionPicker): boolean
	return next(self._actionSet) ~= nil
end

return ScoredActionPicker
