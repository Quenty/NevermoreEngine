--!strict
--[[
	@class DefaultCamera.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Workspace = game:GetService("Workspace")

local CameraFrame = require("CameraFrame")
local DefaultCamera = require("DefaultCamera")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local QFrame = require("QFrame")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("DefaultCamera.SetLastSetCameraFrame", function()
	it("keeps Roblox's camera as the captured state when another camera writes over it", function()
		local camera = Workspace.CurrentCamera :: Camera
		local originalCFrame = camera.CFrame
		JestUtils.afterThis(function()
			camera.CFrame = originalCFrame
		end)

		local defaultCamera = DefaultCamera.new()
		JestUtils.afterThis(defaultCamera)

		local rawDefaultCamera: any = defaultCamera
		defaultCamera:MarkPassthrough()
		camera.CFrame = CFrame.new(1, 2, 3)
		rawDefaultCamera._cameraStateDirty = true

		local writtenCFrame = CFrame.new(9, 9, 9)
		defaultCamera:SetLastSetCameraFrame(
			CameraFrame.new(QFrame.fromCFrameClosestTo(writtenCFrame, QFrame.new()), camera.FieldOfView)
		)
		camera.CFrame = writtenCFrame

		expect(rawDefaultCamera.CameraState.CFrame.Position).toEqual(Vector3.new(1, 2, 3))
	end)
end)
