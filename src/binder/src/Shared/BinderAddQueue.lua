--!strict
--[=[
	Queues instances for a [Binder] and builds them a few per frame.

	@private
	@class BinderAddQueue
]=]

local BinderAddQueue = {}
BinderAddQueue.ClassName = "BinderAddQueue"
BinderAddQueue.__index = BinderAddQueue

export type BinderAddQueue = typeof(setmetatable(
	{} :: {
		_budgetSeconds: number,
		_build: ((Instance) -> ())?,
		_instList: { Instance },
		_instSet: { [Instance]: true },
		_nextIndex: number,
		_buildThread: thread?,
	},
	{} :: typeof({ __index = BinderAddQueue })
))

function BinderAddQueue.new(budgetSeconds: number): BinderAddQueue
	assert(type(budgetSeconds) == "number" and budgetSeconds > 0, "Bad budgetSeconds")

	local self = setmetatable({} :: any, BinderAddQueue)

	self._budgetSeconds = budgetSeconds
	self._build = nil
	self._instList = {}
	self._instSet = {}
	self._nextIndex = 1
	self._buildThread = nil

	return self
end

function BinderAddQueue.Start(self: BinderAddQueue, build: (Instance) -> ()): ()
	self._build = build
end

function BinderAddQueue.Add(self: BinderAddQueue, inst: Instance): ()
	if self._instSet[inst] then
		return
	end

	self._instSet[inst] = true
	table.insert(self._instList, inst)

	if not self._buildThread then
		self._buildThread = task.spawn(self._buildAll, self)
	end
end

function BinderAddQueue.Remove(self: BinderAddQueue, inst: Instance): ()
	self._instSet[inst] = nil
end

function BinderAddQueue._buildAll(self: BinderAddQueue): ()
	local build = assert(self._build, "Not started")

	while self._nextIndex <= #self._instList do
		task.wait()

		local deadline = os.clock() + self._budgetSeconds
		repeat
			local inst = self._instList[self._nextIndex]
			self._nextIndex += 1

			if self._instSet[inst] then
				self._instSet[inst] = nil
				build(inst)
			end
		until self._nextIndex > #self._instList or os.clock() >= deadline
	end

	table.clear(self._instList)
	self._nextIndex = 1
	self._buildThread = nil
end

function BinderAddQueue.Destroy(self: BinderAddQueue): ()
	if self._buildThread and coroutine.running() ~= self._buildThread then
		task.cancel(self._buildThread)
	end
	self._buildThread = nil
	table.clear(self._instList)
	table.clear(self._instSet)
end

return BinderAddQueue
