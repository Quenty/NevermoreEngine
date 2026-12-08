--!nonstrict
local ServerScriptService = game:GetService("ServerScriptService")

local root = ServerScriptService.studiobridgeactionsplugin
local loader = root:FindFirstChild("LoaderUtils", true).Parent
local require = require(loader).bootstrapGame(root)

local NevermoreTestRunnerUtils = require("NevermoreTestRunnerUtils")

return NevermoreTestRunnerUtils.runTestsIfNeededAsync(root)
