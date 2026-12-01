--!strict
--!nolint DeprecatedApi
--[=[
	Helpful functions involving Roblox groups.
	@class GroupUtils
]=]

local require = require(script.Parent.loader).load(script)

local GroupService = game:GetService("GroupService")

local PlayerMock = require("PlayerMock")
local Promise = require("Promise")

local GroupUtils = {}

export type GroupRoleInfo = {
	Name: string,
	Rank: number,
}

export type GroupInfo = {
	Name: string,
	Id: number,
	Owner: {
		Name: string,
		Id: number,
	},
	EmblemUrl: string,
	Description: string,
	Roles: { GroupRoleInfo },
}

type RoleTable = {
	Id: number,
	Name: string,
	Rank: number,
}
type RoleTableList = { RoleTable }
type GetRolesInGroupAsyncResult = {
	IsMember: boolean,
	Roles: RoleTableList,
}

type GetGroupDictionary = {
	Name: string,
	Id: number,
	EmblemUrl: string,
	EmbelmId: number,
	Rank: number, -- deprecated, but probably won't annoy lint:luau
	Role: string, -- deprecated, but probably won't annoy lint:luau
	IsPrimary: boolean,
	IsInClan: boolean, -- deprecated, always false
}
type GetGroupsAsyncResult = { GetGroupDictionary }

--[=[
	Retrieves the rank of the player in the group.

	@param player Player
	@param groupId number
	@return Promise<number> -- Generally from 0 to 255
]=]
function GroupUtils.promiseRankInGroup(player: Player, groupId: number): Promise.Promise<number>
	assert((typeof(player) == "Instance" and player:IsA("Player")) or PlayerMock.isMock(player), "Bad player")
	assert(type(groupId) == "number", "Bad groupId")

	return Promise.spawn(function(resolve, reject)
		local rank: number? = nil

		-- GetRolesInGroupAsync replaces the deprecated GetRankInGroupAsync, but it fails
		-- intermittently (as of June 2, 2026), so fall back to GetGroupsAsync.
		local rolesOk, rolesResult = pcall(GroupUtils._getRolesInGroupAsync, player, groupId)
		if rolesOk then
			local highestRoleTable = GroupUtils._getHighestMemberRoleTable(rolesResult)
			if highestRoleTable then
				rank = highestRoleTable.Rank
			end
		end

		if not rank then
			local groupsOk, groupsResult = pcall(GroupUtils._getGroupsAsync, player)
			if not groupsOk then
				return reject(groupsResult)
			end

			local groupInfo = GroupUtils._findGroupInfo(groupsResult, groupId)
			rank = if groupInfo then groupInfo.Rank else 0
		end

		if type(rank) ~= "number" then
			return reject("Rank is not a number")
		end

		return resolve(rank)
	end)
end

--[=[
	Retrieves the role of the player in the group.

	@param player Player
	@param groupId number
	@return Promise<string>
]=]
function GroupUtils.promiseRoleInGroup(player: Player, groupId: number): Promise.Promise<string>
	assert((typeof(player) == "Instance" and player:IsA("Player")) or PlayerMock.isMock(player), "Bad player")
	assert(type(groupId) == "number", "Bad groupId")

	return Promise.spawn(function(resolve, reject)
		local role: string? = nil

		local rolesOk, rolesResult = pcall(GroupUtils._getRolesInGroupAsync, player, groupId)
		if rolesOk then
			local highestRoleTable = GroupUtils._getHighestMemberRoleTable(rolesResult)
			if highestRoleTable then
				role = highestRoleTable.Name
			end
		end

		if not role then
			local groupsOk, groupsResult = pcall(GroupUtils._getGroupsAsync, player)
			if not groupsOk then
				return reject(groupsResult)
			end

			local groupInfo = GroupUtils._findGroupInfo(groupsResult, groupId)
			role = if groupInfo then groupInfo.Role else nil
		end

		if type(role) ~= "string" then
			return reject("Role is not a string")
		end

		return resolve(role)
	end)
end

--[=[
	Retrieves the ids of every role the player holds in the group. Empty when the player isn't a
	member. Only public roles are listed, since that's all `GetRolesInGroupAsync` returns.

	@param player Player
	@param groupId number
	@return Promise<{ number }>
]=]
function GroupUtils.promiseRoleIdsInGroup(player: Player, groupId: number): Promise.Promise<{ number }>
	assert((typeof(player) == "Instance" and player:IsA("Player")) or PlayerMock.isMock(player), "Bad player")
	assert(type(groupId) == "number", "Bad groupId")

	return Promise.spawn(function(resolve, reject)
		local ok, result = pcall(GroupUtils._getRolesInGroupAsync, player, groupId)
		if not ok then
			return reject(result)
		end

		local roleIdList: { number } = {}
		if result.IsMember then
			for _, roleTable in result.Roles do
				if type(roleTable.Id) == "number" then
					table.insert(roleIdList, roleTable.Id)
				end
			end
		end

		return resolve(roleIdList)
	end)
end

--[=[
	Retrieves groupInfo about a group.

	@param groupId number
	@return Promise<table>
]=]
function GroupUtils.promiseGroupInfo(groupId: number): Promise.Promise<GroupInfo>
	assert(groupId, "Bad groupId")

	return Promise.spawn(function(resolve, reject)
		local groupInfo = nil
		local ok, err = pcall(function()
			groupInfo = GroupService:GetGroupInfoAsync(groupId)
		end)

		if not ok then
			return reject(err)
		end

		if type(groupInfo) ~= "table" then
			return reject("Rank is not a number")
		end

		return resolve(groupInfo)
	end)
end

--[=[
	Retrieves group role info for a given rankId

	@param groupId number
	@param rankId number
	@return Promise<table>
]=]
function GroupUtils.promiseGroupRoleInfo(groupId: number, rankId: number): Promise.Promise<GroupRoleInfo>
	assert(groupId, "Bad groupId")
	assert(rankId, "Bad rankId")

	return GroupUtils.promiseGroupInfo(groupId):Then(function(groupInfo)
		if type(groupInfo.Roles) ~= "table" then
			return Promise.rejected("No Roles table")
		end

		for _, rankInfo in groupInfo.Roles do
			if rankInfo.Rank == rankId then
				return rankInfo
			end
		end

		return Promise.rejected("No rank with given id")
	end)
end

-- A PlayerMock is in no real Roblox group, so mocks answer from the injected engine result instead
-- of a group lookup on a fake UserId. Intercepting here, at the engine call, keeps the parsing and
-- fallback above running for mocks too.
function GroupUtils._getRolesInGroupAsync(player: Player, groupId: number): GetRolesInGroupAsyncResult
	if PlayerMock.isMock(player) then
		return PlayerMock.callMethod(player, "GroupService.GetRolesInGroupAsync", groupId)
	end

	return GroupService:GetRolesInGroupAsync(player.UserId, groupId) :: GetRolesInGroupAsyncResult
end

-- GetRankInGroupAsync is deprecated and rate limited, so the fallback reads every group instead.
-- https://devforum.roblox.com/t/groupservicegetrolesingroupasync-is-not-enabled-yet-wiki-tells-me-to-use-it/4660969
-- https://devforum.roblox.com/t/excessive-rate-limits-when-checking-gamepasses-group-ranks/3549665
function GroupUtils._getGroupsAsync(player: Player): GetGroupsAsyncResult
	if PlayerMock.isMock(player) then
		return PlayerMock.callMethod(player, "GroupService.GetGroupsAsync", 0)
	end

	return GroupService:GetGroupsAsync(player.UserId) :: GetGroupsAsyncResult
end

function GroupUtils._getHighestMemberRoleTable(result: GetRolesInGroupAsyncResult): RoleTable?
	if not result.IsMember then
		return nil
	end

	local highestRank = 0
	local highestRankRoleTable: RoleTable? = nil
	for _, roleTable in result.Roles do
		if roleTable.Rank > highestRank then
			highestRank = roleTable.Rank
			highestRankRoleTable = roleTable
		end
	end
	return highestRankRoleTable
end

function GroupUtils._findGroupInfo(groups: GetGroupsAsyncResult, groupId: number): GetGroupDictionary?
	for _, groupInfo in groups do
		if groupInfo.Id == groupId then
			return groupInfo
		end
	end

	return nil
end

return GroupUtils
