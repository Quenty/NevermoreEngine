--!nonstrict
--[=[
	@class JecsImmediateHooksComponents

	Factory for the components that hold hook state and drive hook cleanup.
]=]

local require = require(script.Parent.loader).load(script)

local Jecst = require("Jecst")

return function(world: Jecst.World)
	local newComponents = {
		MetaHookState = world:component() :: Jecst.Id<{
			filename: string,
			line: number,
			discriminator: any,
			flagForCleanup: boolean,
			shouldCleanupCallback: ((state: any) -> boolean)?,
			runtimePersistent: boolean?,
		}>,
		HookState = world:component() :: Jecst.Id<{ [any]: any }>,
		HookRuntimeBuffer = world:component() :: Jecst.Id<nil>,
	}
	return newComponents
end
