--!nonstrict
--[=[
	@class JecsImmediateInstall

	Factory: `JecsImmediateInstall(components?, isDebug?)` returns an
	ImmediateInstall addon `(rt, scheduler) -> rt'`.

	This adds a JECS world to an immediate runtime.
	It's the basis for the hooks addon, and possibly some or all of your game state.
]=]
local require = require(script.Parent.loader).load(script)

local ImmediateCoreUtils = require("ImmediateCoreUtils")
local ImmediateScheduler = require("ImmediateScheduler")
local Jecs = require("Jecs")
local JecsImmediateCoreComponents = require("JecsImmediateCoreComponents")
local JecsImmediateUtils = require("JecsImmediateUtils")

export type JecsComponentDictionary = JecsImmediateUtils.JecsComponentDictionary
export type JecsAddon = JecsImmediateUtils.JecsAddon
export type ImmediateRuntime_Jecs<Rt> = JecsImmediateUtils.ImmediateRuntime_Jecs<Rt>

local function install<Rt>(rt: Rt, components: JecsComponentDictionary?, isDebug: boolean?)
	local runtime = rt :: Rt & ImmediateCoreUtils.ImmediateRuntime
	local world = Jecs.world(isDebug)
	-- Jecs World has no Destroy; Maid.Add would warn and no-op on cleanup.
	runtime.maid:GiveTask(function()
		world:cleanup()
		table.clear(world)
	end)

	local comps = JecsImmediateCoreComponents(world)
	if components then
		for name, component in pairs(components) do
			comps[name] = component
		end
	end
	JecsImmediateUtils._setupComponentDictionaryWithWorld(world, comps)

	runtime.world = world
	runtime.comps = comps
	runtime.jecs = Jecs

	JecsImmediateUtils._setupRuntimeMaidComponentCallbacks(runtime)

	return runtime :: ImmediateRuntime_Jecs<Rt>
end

return function(components: JecsComponentDictionary?, isDebug: boolean?)
	return function<Rt>(rt: Rt, _scheduler: ImmediateScheduler.ImmediateScheduler): ImmediateRuntime_Jecs<Rt>
		return install(rt, components, isDebug) :: ImmediateRuntime_Jecs<Rt>
	end
end
