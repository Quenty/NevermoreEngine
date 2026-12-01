--!nonstrict
--[=[
	@class JecsImmediateCoreComponents

	Factory for the components every immediate runtime world has. It's a
	function of the world, rather than a table, because each component id is
	created by calling into that world.
]=]

local require = require(script.Parent.loader).load(script)

local Jecs = require("Jecs")
local Jecst = require("Jecst")
local Maid = require("Maid")

return function(world: Jecst.World)
	local newComponents = {
		Name = Jecs.Name,
		Previous = Jecs.Rest,
		ChildOf = Jecs.ChildOf,

		Maid = world:component() :: Jecst.Id<Maid.Maid>,

		_ChangeCallbacks = world:component() :: Jecst.Id<{
			_counter: number,
			callbacks: { [string]: (entity: Jecst.Entity, id: number, data: any) -> () },
		}>,
		_AddCallbacks = world:component() :: Jecst.Id<{
			_counter: number,
			callbacks: { [string]: (entity: Jecst.Entity, id: number, data: any) -> () },
		}>,
		_RemoveCallbacks = world:component() :: Jecst.Id<{
			_counter: number,
			callbacks: { [string]: (entity: Jecst.Entity, id: number, delete: boolean?) -> () },
		}>,
	}
	return newComponents
end
