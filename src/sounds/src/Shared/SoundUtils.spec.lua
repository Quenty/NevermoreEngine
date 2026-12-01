--!strict
--[[
	@class SoundUtils.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local JestUtils = require("JestUtils")
local SoundUtils = require("SoundUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local function newSound(id: SoundUtils.SoundId): Sound
	local sound = SoundUtils.createSoundFromId(id)
	JestUtils.afterThis(sound)
	return sound
end

describe("SoundUtils.toRbxAssetId", function()
	it("should convert a number", function()
		expect(SoundUtils.toRbxAssetId(4255432837)).toEqual("rbxassetid://4255432837")
	end)

	it("should pass a string through", function()
		expect(SoundUtils.toRbxAssetId("rbxassetid://4255432837")).toEqual("rbxassetid://4255432837")
	end)

	it("should convert a numeric SoundId in a table", function()
		expect(SoundUtils.toRbxAssetId({ SoundId = 4255432837 })).toEqual("rbxassetid://4255432837")
	end)
end)

describe("SoundUtils.createSoundFromId", function()
	it("should create a sound from a number", function()
		local sound = newSound(4255432837)

		expect(sound.SoundId).toEqual("rbxassetid://4255432837")
		expect(sound.Name).toEqual("Sound_rbxassetid://4255432837")
		expect(sound.Archivable).toEqual(false)
	end)

	it("should create a sound from a string", function()
		local sound = newSound("rbxassetid://4255432837")

		expect(sound.SoundId).toEqual("rbxassetid://4255432837")
	end)

	it("should create a sound from a table with a numeric SoundId", function()
		local sound = newSound({ SoundId = 4255432837 })

		expect(sound.SoundId).toEqual("rbxassetid://4255432837")
	end)

	it("should create a sound from a table with a string SoundId", function()
		local sound = newSound({ SoundId = "rbxassetid://4255432837" })

		expect(sound.SoundId).toEqual("rbxassetid://4255432837")
	end)

	it("should apply other properties from a table", function()
		local options: any = {
			SoundId = 4255432837,
			Volume = 0.8,
			Looped = true,
			RollOffMaxDistance = 150,
			RollOffMinDistance = 20,
		}
		local sound = newSound(options)

		expect(sound.Volume).toBeCloseTo(0.8, 3)
		expect(sound.Looped).toEqual(true)
		expect(sound.RollOffMaxDistance).toEqual(150)
		expect(sound.RollOffMinDistance).toEqual(20)
	end)

	it("should parent the sound from a table", function()
		local parent = Instance.new("Folder")
		JestUtils.afterThis(parent)

		local options: any = {
			SoundId = 4255432837,
			Parent = parent,
		}
		local sound = newSound(options)

		expect(sound.Parent).toBe(parent)
	end)

	it("should copy a sound instance", function()
		local template = Instance.new("Sound")
		JestUtils.afterThis(template)
		template.SoundId = "rbxassetid://4255432837"
		template.Volume = 0.6

		local sound = newSound(template)

		expect(sound).never.toBe(template)
		expect(sound.SoundId).toEqual("rbxassetid://4255432837")
		expect(sound.Volume).toBeCloseTo(0.6, 3)
	end)
end)

describe("SoundUtils.cloneMerge", function()
	it("should use the overwrite table's numeric SoundId", function()
		local sound = SoundUtils.cloneMerge(1234, { SoundId = 4255432837 }) :: Sound
		JestUtils.afterThis(sound)

		expect(sound.SoundId).toEqual("rbxassetid://4255432837")
	end)
end)
