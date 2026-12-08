--!strict
--[=[
	@class LocalizationServiceUtils
]=]

local require = require(script.Parent.loader).load(script)

local LocalizationService = game:GetService("LocalizationService")
local RunService = game:GetService("RunService")

local Promise = require("Promise")
local PromiseMaidUtils = require("PromiseMaidUtils")

local TIMEOUT_SECONDS = if RunService:IsStudio() then 0.5 else 20

local ERROR_PUBLISH_REQUIRED = "Publishing the game is required to use GetTranslatorForPlayerAsync API."
local ERROR_TIMEOUT =
	string.format("GetTranslatorForPlayerAsync is still pending after %f, using local table", TIMEOUT_SECONDS)

local LocalizationServiceUtils = {}

--[=[
	Promises the engine's translator for the locale.

	@param localeId string
	@return Promise<Translator>
]=]
function LocalizationServiceUtils.promiseTranslatorForLocale(localeId: string): Promise.Promise<Translator>
	return Promise.spawn(function(resolve, reject)
		local translator: Translator? = nil
		local ok, err = pcall(function()
			translator = LocalizationService:GetTranslatorForLocaleAsync(localeId)
		end)

		if not ok then
			return reject(err or "Failed to GetTranslatorForLocaleAsync")
		end

		if typeof(translator) ~= "Instance" then
			return reject("Translator was not returned")
		end

		return resolve(translator :: Translator)
	end)
end

--[=[
	Promises the engine's translator for the player. Falls back to the local translation table when the
	cloud translator fails or takes too long, which it always does in an unpublished place.

	@param player Player
	@return Promise<Translator>
]=]
function LocalizationServiceUtils.promisePlayerTranslator(player: Player): Promise.Promise<Translator>
	local promiseTranslator = Promise.spawn(function(resolve, reject)
		local translator: Translator? = nil
		local ok, err = pcall(function()
			translator = LocalizationService:GetTranslatorForPlayerAsync(player)
		end)

		if not ok then
			return reject(err or "Failed to GetTranslatorForPlayerAsync")
		end

		if typeof(translator) ~= "Instance" then
			return reject("Translator was not returned")
		end

		return resolve(translator :: Translator)
	end)

	PromiseMaidUtils.whilePromise(promiseTranslator, function(maid)
		maid:GiveTask(task.delay(TIMEOUT_SECONDS, function()
			promiseTranslator:Reject(ERROR_TIMEOUT)
		end))
	end)

	return (
		promiseTranslator:Catch(function(err)
			if err ~= ERROR_PUBLISH_REQUIRED and err ~= ERROR_TIMEOUT then
				warn(string.format("[LocalizationServiceUtils.promisePlayerTranslator] - %s", tostring(err)))
			end

			-- Fallback to just local stuff
			local translator = LocalizationService:GetTranslatorForPlayer(player)
			return translator
		end) :: any
	) :: Promise.Promise<Translator>
end

return LocalizationServiceUtils
