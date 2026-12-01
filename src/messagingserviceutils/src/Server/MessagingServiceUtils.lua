--!strict
--[=[
	@class MessagingServiceUtils
]=]

local require = require(script.Parent.loader).load(script)

local HttpService = game:GetService("HttpService")
local MessagingService = game:GetService("MessagingService")

local Promise = require("Promise")

local DEBUG_PUBLISH = false
local DEBUG_SUBSCRIBE = false

local MessagingServiceUtils = {}

--[=[
	The message as MessagingService delivers it to a subscriber.

	@interface SubscriptionData
	.Data any -- The message that was published
	.Sent number -- When the message was sent
	@within MessagingServiceUtils
]=]
export type SubscriptionData = {
	Data: any,
	Sent: number,
}

--[=[
	Wraps MessagingService:PublishAsync(topic, message)
	@param topic string
	@param message any
	@param messagingService any? -- Injection seam; defaults to the real MessagingService
	@return Promise
]=]
function MessagingServiceUtils.promisePublish(topic: string, message: any?, messagingService: any?): Promise.Promise<()>
	assert(type(topic) == "string", "Bad topic")

	local robloxMessagingService = messagingService or MessagingService

	return Promise.spawn(function(resolve, reject)
		if DEBUG_PUBLISH then
			print(string.format("Publishing on %q: ", topic), MessagingServiceUtils.toHumanReadable(message))
		end

		local ok, err = pcall(function()
			robloxMessagingService:PublishAsync(topic, message)
		end)
		if not ok then
			if DEBUG_PUBLISH then
				warn(string.format("Failed to publish on %q due to %q", topic, err or "nil"))
			end
			return reject(err)
		end
		return resolve()
	end)
end

--[=[
	Wraps MessagingService:SubscribeAsync(topic, callback)
	@param topic string
	@param callback (SubscriptionData) -> ()
	@param messagingService any? -- Injection seam; defaults to the real MessagingService
	@return Promise<RBXScriptConnection>
]=]
function MessagingServiceUtils.promiseSubscribe(
	topic: string,
	callback: (SubscriptionData) -> (),
	messagingService: any?
): Promise.Promise<RBXScriptConnection>
	assert(type(topic) == "string", "Bad topic")
	assert(type(callback) == "function", "Bad callback")

	local robloxMessagingService = messagingService or MessagingService

	if DEBUG_SUBSCRIBE then
		print(string.format("Listening on %q", topic))

		local oldCallback = callback
		callback = function(message: SubscriptionData)
			print(string.format("Received on %q", topic), MessagingServiceUtils.toHumanReadable(message))
			oldCallback(message)
		end
	end

	return Promise.spawn(function(resolve, reject)
		local connection
		local ok, err = pcall(function()
			connection = robloxMessagingService:SubscribeAsync(topic, callback)
		end)
		if not ok then
			if DEBUG_SUBSCRIBE then
				warn(string.format("Failed to subscribe on %q due to %q", topic, err or "nil"))
			end
			return reject(err)
		end

		return resolve(connection)
	end)
end

--[=[
	Formats a message for debug output, JSON encoding tables.

	@param message any
	@return string
]=]
function MessagingServiceUtils.toHumanReadable(message: any): string
	if type(message) ~= "table" then
		return tostring(message)
	end

	return HttpService:JSONEncode(message)
end

return MessagingServiceUtils
