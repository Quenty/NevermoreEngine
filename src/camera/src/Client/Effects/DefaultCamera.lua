--!strict
--[=[
	Hack to maintain default camera control by binding before and after the camera update cycle.
	This allows other cameras to build off of the "default" camera while maintaining the same Roblox control scheme.

	This camera is automatically setup by the [CameraStackService](/api/CameraStackService).
	@class DefaultCamera
]=]

local require = require(script.Parent.loader).load(script)

local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CFrameUtils = require("CFrameUtils")
local CameraEffectUtils = require("CameraEffectUtils")
local CameraFrame = require("CameraFrame")
local CameraState = require("CameraState")
local Maid = require("Maid")
local Observable = require("Observable")
local Rx = require("Rx")
local SummedCamera = require("SummedCamera")
local ValueObject = require("ValueObject")

local EPSILON = 0.001

local DefaultCamera = {}
DefaultCamera.ClassName = "DefaultCamera"

export type DefaultCamera =
	typeof(setmetatable(
		{} :: {
			CameraState: CameraState.CameraState,
			_key: string,
			_maid: Maid.Maid,
			_isFirstPerson: ValueObject.ValueObject<boolean>,
			_cameraState: CameraState.CameraState,
			_cameraStateDirty: boolean,
			_passthrough: boolean,
			_robloxOverridden: boolean,
			_lastCameraFrame: CameraFrame.CameraFrame?,
		},
		{} :: typeof({ __index = DefaultCamera })
	))
	& CameraEffectUtils.CameraEffect

--[=[
	Constructs a new DefaultCamera

	@return DefaultCamera
]=]
function DefaultCamera.new(): DefaultCamera
	local self: DefaultCamera = setmetatable({} :: any, DefaultCamera)

	self._key = HttpService:GenerateGUID(false)
	self._maid = Maid.new()
	self._cameraState = CameraState.new(Workspace.CurrentCamera)
	self._cameraStateDirty = false
	self._passthrough = false
	self._robloxOverridden = false

	self._isFirstPerson = self._maid:Add(ValueObject.new(false, "boolean"))

	return self
end

function DefaultCamera.__add(self: DefaultCamera, other: CameraEffectUtils.CameraEffect)
	return SummedCamera.new(self, other)
end

--[=[
	Overrides the global field of view in the cached camera state
	@param fieldOfView number
]=]
function DefaultCamera.SetRobloxFieldOfView(self: DefaultCamera, fieldOfView: number)
	self:_resolveCameraState()
	self._cameraState.FieldOfView = fieldOfView
	self._passthrough = false
	self._robloxOverridden = true
end

-- Back compat
DefaultCamera.OverrideGlobalFieldOfView = DefaultCamera.SetRobloxFieldOfView

--[=[
	Sets the Roblox camera state to look at things

	@param cameraState CameraState
]=]
function DefaultCamera.SetRobloxCameraState(self: DefaultCamera, cameraState: CameraState.CameraState)
	self._cameraState = cameraState or error("No CameraState")
	self._cameraStateDirty = false
	self._passthrough = false
	self._robloxOverridden = true
end

-- Back compat
DefaultCamera.OverrideCameraState = DefaultCamera.SetRobloxCameraState

--[=[
	Sets the CFrame of the Roblox Camera

	@param cframe CFrame
]=]
function DefaultCamera.SetRobloxCFrame(self: DefaultCamera, cframe: CFrame)
	self:_resolveCameraState()
	self._cameraState.CFrame = cframe
	self._passthrough = false
	self._robloxOverridden = true

	if self._lastCameraFrame then
		self._lastCameraFrame.CFrame = cframe
	end
end

--[=[
	Gets the current Roblox camera state, free of any influence

	@return CameraState
]=]
function DefaultCamera.GetRobloxCameraState(self: DefaultCamera): CameraState.CameraState
	self:_resolveCameraState()
	return self._cameraState
end

--[=[
	Sets the camera state different

	@param cameraFrame CameraState | nil
]=]
function DefaultCamera.SetLastSetCameraFrame(self: DefaultCamera, cameraFrame: CameraFrame.CameraFrame)
	self:_resolveCameraState()
	self._lastCameraFrame = CameraFrame.new(cameraFrame.QFrame, cameraFrame.FieldOfView)
	self._passthrough = false
	self._robloxOverridden = false
end

--[=[
	Marks that nothing changed the Roblox camera this frame, so the next update leaves Roblox's camera
	as it is instead of restoring the captured state. The next `SetRoblox*` call or
	[DefaultCamera.SetLastSetCameraFrame] clears it.

	Refuses when a `SetRoblox*` call happened since the last time this was asked, since that change
	still has to be written to the camera.

	@return boolean -- True if marked
]=]
function DefaultCamera.MarkPassthrough(self: DefaultCamera): boolean
	if self._robloxOverridden then
		self._robloxOverridden = false
		return false
	end

	self._lastCameraFrame = nil
	self._passthrough = true
	return true
end

--[=[
	Stops passing Roblox's camera through, so the next update restores the captured state again.
	Used while nothing on the stack writes the camera, such as while it is disabled.
]=]
function DefaultCamera.ClearPassthrough(self: DefaultCamera)
	self:_resolveCameraState()
	self._passthrough = false
end

function DefaultCamera._resolveCameraState(self: DefaultCamera)
	if self._cameraStateDirty then
		self._cameraStateDirty = false
		self._cameraState = CameraState.new(Workspace.CurrentCamera)
	end
end

--[=[
	Gets whether the Roblox camera is in first person
]=]
function DefaultCamera.IsFirstPerson(self: DefaultCamera): boolean
	return self._isFirstPerson.Value
end

--[=[
	Gets whether the Roblox camera is in first person

	@return Observable<boolean>
]=]
function DefaultCamera.ObserveIsFirstPerson(self: DefaultCamera): Observable.Observable<boolean>
	return self._isFirstPerson:Observe()
end

--[=[
	Gets whether the Roblox camera is in first person

	@param predicate ((inFirstPerson: boolean) -> boolean)?
	@return Observable<Brio<boolean>>
]=]
function DefaultCamera.ObserveIsFirstPersonBrio(self: DefaultCamera, predicate: Rx.Predicate<boolean>?)
	return self._isFirstPerson:ObserveBrio(predicate)
end

--[=[
	Binds the camera to RunService RenderStepped event.

	:::tip
	Be sure to call UnbindFromRenderStep when using this.
	:::
]=]
function DefaultCamera.BindToRenderStep(self: DefaultCamera): Maid.Maid
	local maid = Maid.new()

	RunService:BindToRenderStep("DefaultCamera_Preupdate" .. self._key, Enum.RenderPriority.Camera.Value - 2, function()
		local camera = Workspace.CurrentCamera

		if self._passthrough then
			return
		end
		self:_resolveCameraState()

		if self._lastCameraFrame then
			-- Assume something wrote these values and so we should
			-- pass these through to Roblox's camera

			if not CFrameUtils.areClose(self._lastCameraFrame.CFrame, camera.CFrame, EPSILON) then
				self._cameraState.CFrame = camera.CFrame
			end

			if math.abs(self._lastCameraFrame.FieldOfView - camera.FieldOfView) > EPSILON then
				self._cameraState.FieldOfView = camera.FieldOfView
			end

			self._lastCameraFrame = nil
		end

		-- Restore our state
		self._cameraState:Set(camera)
	end)

	RunService:BindToRenderStep(
		"DefaultCamera_PostUpdate" .. self._key,
		Enum.RenderPriority.Camera.Value + 2,
		function()
			local camera = Workspace.CurrentCamera

			-- Based upon Roblox's camera scripts
			local distance = (camera.CFrame.Position - camera.Focus.Position).magnitude
			self._isFirstPerson.Value = distance <= 0.75

			if self._passthrough then
				self._cameraStateDirty = true
			else
				self._cameraState = CameraState.new(camera)
				self._cameraStateDirty = false
			end
		end
	)

	maid:GiveTask(function()
		self._isFirstPerson.Value = false
		RunService:UnbindFromRenderStep("DefaultCamera_Preupdate" .. self._key)
		RunService:UnbindFromRenderStep("DefaultCamera_PostUpdate" .. self._key)
	end)

	self._cameraState = CameraState.new(Workspace.CurrentCamera)

	self._maid._binding = maid

	return maid
end

--[=[
	Unbinds the camera from the RunService
]=]
function DefaultCamera.UnbindFromRenderStep(self: DefaultCamera)
	self._maid._binding = nil
end

--[=[
	Cleans up the binding
]=]
function DefaultCamera.Destroy(self: DefaultCamera)
	self._maid:DoCleaning()
end

--[=[
	The current state.
	@readonly
	@prop CameraState CameraState
	@within DefaultCamera
]=]
function DefaultCamera.__index(self: DefaultCamera, index)
	if index == "CameraState" then
		DefaultCamera._resolveCameraState(self)
		return rawget(self, "_cameraState")
	elseif index == "_maid" or index == "_lastCameraFrame" or index == "_key" then
		return rawget(self, index)
	else
		return DefaultCamera[index]
	end
end

return DefaultCamera
