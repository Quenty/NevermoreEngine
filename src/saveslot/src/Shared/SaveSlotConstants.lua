--!strict
--[=[
	@class SaveSlotConstants
]=]

local require = require(script.Parent.loader).load(script)

local Table = require("Table")

return Table.readonly({
	SYSTEM_STORE_KEY = "SaveSlots",
	SLOT_STORE_KEY = "slots",
	METADATA_STORE_KEY = "slotMetadata",
	METADATA_CONTAINER_NAME = "SaveSlots",
	TELEPORT_DATA_SLOT_KEY = "IncomingSaveSlotId",
	-- Carries the shared-store key of a transferable ephemeral slot across a teleport (trusted band).
	TELEPORT_DATA_EPHEMERAL_KEY = "IncomingEphemeralSaveSlotKey",
	DEFAULT_SLOT_INDEX = 1,
	-- Every ephemeral slot carries this index. Ephemeral slots are told apart by their IsEphemeral
	-- property and skipped by every index lookup, so the index never routes anything and any number of
	-- them can coexist. A real index is always >= 1, which leaves 0 free for admin commands to name the
	-- active ephemeral slot by.
	EPHEMERAL_SLOT_INDEX = 0,
})
