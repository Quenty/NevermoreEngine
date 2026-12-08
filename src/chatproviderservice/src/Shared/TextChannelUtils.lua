--!strict
--[=[
	Utility functions for querying text channels.
	@class TextChannelUtils
]=]

local TextChatService = game:GetService("TextChatService")

local TextChannelUtils = {}

--[=[
	Returns the default general text channel, if TextChatService has created it.

	@return TextChannel?
]=]
function TextChannelUtils.getDefaultTextChannel(): TextChannel?
	return TextChannelUtils.getTextChannel("RBXGeneral")
end

--[=[
	Returns the text channel with the given name, if it exists.

	@param channelName string
	@return TextChannel?
]=]
function TextChannelUtils.getTextChannel(channelName: string): TextChannel?
	local channels = TextChannelUtils.getTextChannels()
	if channels == nil then
		return nil
	end

	local found = channels:FindFirstChild(channelName)
	if found == nil or not found:IsA("TextChannel") then
		return nil
	end

	return found
end

--[=[
	Returns the folder TextChatService keeps its text channels in, if it exists.

	@return Instance?
]=]
function TextChannelUtils.getTextChannels(): Instance?
	return TextChatService:FindFirstChild("TextChannels")
end

return TextChannelUtils
