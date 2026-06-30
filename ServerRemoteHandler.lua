local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")

local Lerp = require(ReplicatedStorage.Modules.Lerp)

ReplicatedStorage.Remotes.SetDroneOperator.OnServerEvent:Connect(function(Player,drone,set)
	if not drone or not drone:FindFirstChild("Main") then return end
	if set then
		drone:SetAttribute("LastOperator",Player.Name)
		drone:SetAttribute("Operator",Player.Name)
		drone.Main:SetNetworkOwner(Player)
	else
		drone:SetAttribute("Operator","")
		drone.Main:SetNetworkOwner(nil)
	end
end)

ReplicatedStorage.Remotes.InflictDroneDamage.OnServerEvent:Connect(function(Player,drone,dmg)
	if not drone or not drone:FindFirstChild("Main") then return end
	if drone:GetAttribute("Operator") ~= Player.Name then return end
	drone:SetAttribute("Health",drone:GetAttribute("Health")-dmg)
end)
