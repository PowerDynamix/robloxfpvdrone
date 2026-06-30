local Model = script.Parent
local Main = Model:WaitForChild("Main")

local Customs = {
	OnDeath = function()
		Main.Color = Color3.fromRGB(30,30,30)
		local spark = script.Sparks
		spark.Parent = Main
		spark.Enabled = true
		local sparkleA = script.Sparkle
		sparkleA.Parent = Main
		sparkleA:Play()
		sparkleA.Ended:Wait()
		if Model and Main then
			spark.Enabled = false
			task.delay(10,function()
				if Model then
					Model:Destroy()
				end
			end)
		end
	end,
}

return Customs
