--!nonstrict
--[[
	@class Signal.story
]]

local require = (require :: any)(
		game:GetService("ServerScriptService"):FindFirstChild("LoaderUtils", true).Parent
	).bootstrapStory(script) :: typeof(require(script.Parent.loader).load(script))

local Signal = require("Signal")

return function(_target)
	local signal = Signal.new()

	local connectionList = {}
	local disconnectingIndexSet = { [5] = true, [1] = true }
	local connectingIndex = 5
	local fireCount = 0
	for index = 1, 5 do
		connectionList[index] = signal:Connect(function()
			fireCount += 1

			if index == connectingIndex then
				signal:Connect(function()
					fireCount += 1
				end)
			end

			if disconnectingIndexSet[index] then
				connectionList[index]:Disconnect()
			end
		end)
	end

	assert(signal:GetConnectionCount() == 5, "Connection count should be 5")
	assert(fireCount == 0, "Bad fireCount")

	signal:Fire()

	assert(signal:GetConnectionCount() == 4, "Connection count should be 4")
	assert(fireCount == 5, "Bad fireCount")
	print("Done")

	return function()
		signal:Destroy()
	end
end
