local Model = script.Parent
local Main = Model:WaitForChild("Main")
local Customs = require(script.Parent:WaitForChild("DroneCustoms"))

Main.Touched:Connect(function(hit)
	if hit.Parent == Model then return end
	if not hit.CanCollide then return end
	if Model:GetAttribute("Hit") then return end
	if Model.Main.AssemblyLinearVelocity.Magnitude < Model:GetAttribute("HitDmgMinSpeed") then return end
	Model:SetAttribute("Hit",true)
	local dmg = Model:GetAttribute("HitMinDmg") * (Model.Main.AssemblyLinearVelocity.Magnitude/Model:GetAttribute("HitDmgMinSpeed"))^1.5
	Model:SetAttribute("Health",Model:GetAttribute("Health")-dmg)
	Main.Hit:Play()
	task.wait(0.5)
	if Model and Main then
		Model:SetAttribute("Hit",false)
	end
end)

Model:GetAttributeChangedSignal("Health"):Connect(function()
	if not Model or not Main or not Main:FindFirstChild("Center") then return end
	if Model:GetAttribute("Health") <= 0 then
		Model.Main.Center:Destroy()
		Model:SetAttribute("Operator","")
		Model.Main:SetNetworkOwner(nil)
		Customs.OnDeath()
	end
end)
