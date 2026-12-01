--!strict
--[=[
	Provides permissions from the roles a player holds in a group. See
	[PermissionProviderUtils.createGroupRoleConfig].

	@server
	@class GroupRolePermissionProvider
]=]

local require = require(script.Parent.loader).load(script)

local BasePermissionProvider = require("BasePermissionProvider")
local GroupUtils = require("GroupUtils")
local PermissionLevel = require("PermissionLevel")
local PermissionProviderConstants = require("PermissionProviderConstants")
local PermissionProviderUtils = require("PermissionProviderUtils")
local PlayerMock = require("PlayerMock")
local Promise = require("Promise")
local RxPlayerUtils = require("RxPlayerUtils")
local Set = require("Set")

local GroupRolePermissionProvider = setmetatable({}, BasePermissionProvider)
GroupRolePermissionProvider.__index = GroupRolePermissionProvider
GroupRolePermissionProvider.ClassName = "GroupRolePermissionProvider"

export type GroupRolePermissionProvider =
	typeof(setmetatable(
		{} :: {
			_config: PermissionProviderUtils.GroupRoleConfig,
			_allowedAdminRoleIdSet: Set.Set<number>,
			_allowedCreatorRoleIdSet: Set.Set<number>,
			_roleIdsPromiseByUserId: { [number]: Promise.Promise<{ number }> },
		},
		{} :: typeof({ __index = GroupRolePermissionProvider })
	))
	& BasePermissionProvider.BasePermissionProvider

--[=[
	@param config GroupRoleConfig
	@return GroupRolePermissionProvider
]=]
function GroupRolePermissionProvider.new(config: PermissionProviderUtils.GroupRoleConfig): GroupRolePermissionProvider
	local self: GroupRolePermissionProvider =
		setmetatable(BasePermissionProvider.new(config) :: any, GroupRolePermissionProvider)

	assert(self._config.type == PermissionProviderConstants.GROUP_ROLE_CONFIG_TYPE, "Bad configType")

	self._allowedCreatorRoleIdSet = Set.fromList(self._config.creatorRoleIds)
	self._allowedAdminRoleIdSet = Set.union(Set.fromList(self._config.adminRoleIds), self._allowedCreatorRoleIdSet)

	self._roleIdsPromiseByUserId = {}

	return self
end

--[=[
	Starts the permission provider. Should be done via ServiceBag.
]=]
function GroupRolePermissionProvider.Start(self: GroupRolePermissionProvider)
	assert(self._config, "Bad config")

	getmetatable(GroupRolePermissionProvider).Start(self)

	self._maid:GiveTask(RxPlayerUtils.observePlayersBrio():Subscribe(function(brio)
		if brio:IsDead() then
			return
		end

		local maid, player = brio:ToMaidAndValue()
		local userId = self:_getUserId(player)
		local promise = self:_promiseRoleIds(player)

		maid:GiveTask(function()
			self:_forgetRoleIdsPromise(userId, promise)
			promise:Reject()
		end)
	end))

	return self
end

--[=[
	Returns whether the player is at a specific permission level

	@param player Player
	@param permissionLevel PermissionLevel
	@return Promise<boolean>
]=]
function GroupRolePermissionProvider.PromiseIsPermissionLevel(
	self: GroupRolePermissionProvider,
	player: Player,
	permissionLevel: PermissionLevel.PermissionLevel
): Promise.Promise<boolean>
	assert((typeof(player) == "Instance" and player:IsA("Player")) or PlayerMock.isMock(player), "Bad player")
	assert(player:IsDescendantOf(game), "Bad player")
	assert(PermissionLevel:IsValue(permissionLevel))

	local allowedRoleIdSet
	if permissionLevel == PermissionLevel.ADMIN then
		allowedRoleIdSet = self._allowedAdminRoleIdSet
	elseif permissionLevel == PermissionLevel.CREATOR then
		allowedRoleIdSet = self._allowedCreatorRoleIdSet
	else
		error("Unknown permissionLevel")
	end

	return self:_promiseRoleIds(player):Then(function(heldRoleIdList: { number })
		for _, roleId in heldRoleIdList do
			if allowedRoleIdSet[roleId] then
				return true
			end
		end
		return false
	end)
end

function GroupRolePermissionProvider._promiseRoleIds(
	self: GroupRolePermissionProvider,
	player: Player
): Promise.Promise<{ number }>
	local userId = self:_getUserId(player)
	local cached = self._roleIdsPromiseByUserId[userId]
	if cached then
		return cached
	end

	local promise = GroupUtils.promiseRoleIdsInGroup(player, self._config.groupId)
	self._roleIdsPromiseByUserId[userId] = promise
	promise:Catch(function()
		self:_forgetRoleIdsPromise(userId, promise)
	end)

	return promise
end

function GroupRolePermissionProvider._forgetRoleIdsPromise(
	self: GroupRolePermissionProvider,
	userId: number,
	promise: Promise.Promise<{ number }>
)
	if self._roleIdsPromiseByUserId[userId] == promise then
		self._roleIdsPromiseByUserId[userId] = nil
	end
end

function GroupRolePermissionProvider._getUserId(_self: GroupRolePermissionProvider, player: Player): number
	return if PlayerMock.isMock(player) then PlayerMock.read(player, "UserId") else player.UserId
end

return GroupRolePermissionProvider
