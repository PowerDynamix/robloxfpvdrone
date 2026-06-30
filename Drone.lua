--DRONE SCRIPT
--Main script, does not work outside of the roblox place file, stored here for study purposes.
local Drone = {}
Drone.__index = Drone --Allow for main function table to be merged into a metatable, creating a class

--SERVICES
local CAS = game:GetService("ContextActionService") --For input purposes
local UIS = game:GetService("UserInputService") --For checking input modes
local RS = game:GetService("RunService") --For yielding functions per frame for smooth throttle decay and camera update 
local RepStore = game:GetService("ReplicatedStorage") --Access needed modules and remotes
local Players = game:GetService("Players") --Cached for future use when it comes to checking teams, etc.
local Player = Players.LocalPlayer --Cache for later access to the input script when we need to return to normal inputs during drone exit
local UI = Player.PlayerGui:WaitForChild("DroneUi") --HUD
local Camera = workspace.CurrentCamera --Cache camera object for updating position in the display RenderStep.

--CONSTANTS
local gravity = workspace.Gravity --Cache gravity for later physics calculations so it won't be regrabbed every frame since this is constant for my game's purpose

--MODULES
--Drone model might be more than one part, so getting the mass of the model instead of primary part will solve this issue when calculating force
local GetModelMass = require(RepStore.Modules.GetModelMass) --Module used to get the mass of the drone model; 
local MobileInput = require(RepStore.Modules.MobileInputService) --Custom module used for mobile input buttons and joysticks

--KEYBOARD INPUTS
--1 means increase, -1 means decrease
--Drone motion inputs are stored here for simple mapping of the axis to their inputs
--Due to the lack of a joysticks in keyboard we are subbing the left joystick for WASD and the right joystick for arrow keys.  
--BindInputs function explains how actual drone controller joysticks map its axes to the axes of the drone
local keyboardMotionInputs = {
	throttleUp = {1, "Thrust", Enum.KeyCode.W},
	throttleDown = {-1, "Thrust", Enum.KeyCode.S},
	pitchUp = {1, "Pitch", Enum.KeyCode.Up},
	pitchDown = {-1, "Pitch", Enum.KeyCode.Down},
	yawLeft = {1, "Yaw", Enum.KeyCode.Q},
	yawRight = {-1, "Yaw", Enum.KeyCode.E},
	rollLeft = {1, "Roll", Enum.KeyCode.Left},
	rollRight = {-1, "Roll", Enum.KeyCode.Right},
}

--Constructor
--Input handler already has proper set up so client has network ownership of drone, so need to call it ehre
function Drone.new(model)
	local self = {}
	self.Model = model --Store the physical drone model
	self.Mass = GetModelMass(self.Model) --Cache mass for later force calculations instead of retrieving it every frame since this will remain constant

	-- DRONE AXIS CONTROLS
	--Throttle: How strong should drone accelerate:
	--Magnitude: How strong should the throttle increase acceleration; 
	--    Magnitude value exists in order to have a realistic experience with controlling drones with a mobile joystick input.
	--**ing: Whether the drone force or torque is active
	--Thrust: Forward Acceleration
	self.ThrustThrottle = 0
	self.ThrustMagnitude = 1
	self.Thrusting = false

	--Pitch: local rotation in the X-axis
	self.PitchThrottle = 0
	self.PitchMagnitude = 1
	self.Pitching = false

	--Yaw: local rotation in the Y-axis
	self.YawThrottle = 0
	self.YawMagnitude = 1
	self.Yawing = false

	--Roll: local rotation in the Z-axis
	self.RollThrottle = 0
	self.RollMagnitude = 1
	self.Rolling = false

	--Create class so the input client can treat this as an object for cleaner usage
	setmetatable(self, Drone)

	--Call this function to check if the drone already has the needed physics bodies, and if not, create them.
	self:Initalize()

	return self
end

--Handler function that checks if the drone as a whole and its vital parts still exist so other functions and the input handler do not except during gameplay
function Drone:DoesExist()
	return self.Model -- Check if model still exists
		and self.Model:FindFirstChild("Main")  --Check if primary part still exists since often times the script will error as it finds the drone model, but not its primary part
		and self.Model.Main:FindFirstChild("Center") --Check if attachment still exists
end

--[[DIRECTION PARAMETERS:
*1: Positive direction
*0: No direction
*-1: Negative direction
]]
--Adjust a drone throttle based on the input parameters whenever the needed input is active
--Called in the needed input functions bound in :BindInputs()
function Drone:AdjustAxis(direction,axisName)
	local flag = axisName.."ing" --Flag to check whether input is active or not
	local throttle = axisName.."Throttle" --Throttle to adjust

	if direction == 0 then --Disable torque if input is released, so the drone can stop rotating
		self[flag] = false
		return --Avoid redundant creation of new thread
	end

	self[flag] = true --Enable for the loop thread to begin functioning
	--Task.spawn is used so adjusting throttle can be done in a separate thread while still listening to the flag value;
	--The separate threading allows for various forces/torques to be applied to the drone at once
	task.spawn(function(self,d)
		--While input is active, gradually increase force magnitude and clamp it to a range
		--Direction is passed into thread for safety. 
		--Clamp values are chosen for best results in capping speed and for readability to the drone user in the HUD
		while self[flag] do
			self[throttle] = math.clamp(
				self[throttle] + d,
				-100 * (self[axisName.."Magnitude"] or 1), --Have the one value to resolve the rare issue that the magnitude flag is nil
				100 * (self[axisName.."Magnitude"] or 1)
			)
			RS.Stepped:Wait() --Use RS stepped to avoid conflicts with physics updates.
		end
	end, self,direction)
end

--Some drones go uninitalized, so this is a safety check
function Drone:Initalize()
	if not self:DoesExist() then Player.PlayerScripts.InputHandler:SetAttribute("InputMode","Normal") return end --Exit drone inputs if drone is destroyed
	local Main = self.Model.Main --Cache for cleaner usage

	--VectorForce is used for the smoothest experience when thrusting the drone compared to LinearVelocity and AlignPosition
	--Force will be restricted by drag calculations later on, so it will not spiral into the void
	if not Main:FindFirstChild("Thrust") then
		local Thrust = Instance.new("VectorForce")
		Thrust.Name = "Thrust" --Upward push force; Name it thrust for future implementions of other forces such as wind and collisions
		Thrust.RelativeTo = Enum.ActuatorRelativeTo.World --Force is applied in world space to avoid excess force issues especially when drone is at odd orientations in X/Z axis
		Thrust.Attachment0 = Main.Center
		Thrust.Parent = Main
		Thrust.Force = Vector3.new(0,self.Mass*gravity,0) --Keep the drone floating while initalized by countering gravity
	end
	--Alignorientation here is used rather than AngularVelocity since it provides a smoother rotation experience with calculating magnitude and throttle compared to just setting a constant velocity
	--Torque is not used due to the complex physics calculations that are needed for calculating lever arm or inertia.
	if not Main:FindFirstChild("AlignOrientation") then
		local AlignOrientation = Instance.new("AlignOrientation")
		AlignOrientation.Mode = Enum.OrientationAlignmentMode.OneAttachment --Drone only has one attachment
		AlignOrientation.Attachment0 = Main.Center
		AlignOrientation.Responsiveness = math.huge --We want rotation response to be near instant
		AlignOrientation.CFrame = CFrame.new(Vector3.zero, Main.CFrame.LookVector) --Keep drone facing its direction
		AlignOrientation.Parent = Main
	end
	Main.Throttle:Play() --Play motion audio for player to listen to
end

--Function decays throttles to 0 in order to avoid infinite movement of the drone when input is released during earlier tests with script.
--Called in Simulate function for smooth frame based motion update.
function Drone:DecayThrottle(axis)
	local throttleName = axis.."Throttle" --Strength of force/torque
	local flag = axis.."ing" --Value that allows application of force while input is active.

	if self[flag] then return end --Do not decay if input is active

	--Decay throttle depending on sign, if negative: increment until 0; if positive: decrement until 0
	if self[throttleName] > 0 then
		self[throttleName] = math.max(0,self[throttleName]-1)
	elseif self[throttleName] < 0 then
		self[throttleName] = math.min(0,self[throttleName]+1)
	end
end

--Called in the Simulatte function so the drone user can check for vital values during motion
function Drone:UpdateUI()
	local hPercentage = self.Model:GetAttribute("Health")/self.Model:GetAttribute("MaxHealth")
	UI.Healthbar.hPercentage.Text = "Health: "..tostring(math.round(hPercentage*100)).."%" --Update health percentage
	UI.Healthbar.Bar.Slider.Size = UDim2.new(hPercentage,0,1,0) --Update health bar

	UI.Speed.Text = "Speed: "..tostring(math.round(self.Model.Main.AssemblyLinearVelocity.Magnitude)) .. " studs/s" --Update speed in studs per second via velocity magnitude
	UI.Throttle.Text = "Throttle: "..tostring(math.round(self.ThrustThrottle)) .. "%" --Update throttle in percent, no need for shifting places since throttle ranges from -100 to 100

	UI.Rotator.Rotation = -math.round(self.Model.Main.Orientation.Z) --Update local tilt
end

--The main function of the entire module that handles physics, input decay, audio, and UI updates.
function Drone:Simulate(dt) --Dt is used to adjust for any rotation bugs that could occur due to varied framerates; Not needed for linear force calculations since that is applied every frame
	if not self:DoesExist() then Player.PlayerScripts.InputHandler:SetAttribute("InputMode","Normal") return end --Stop if drone does not exist
	local maxThrottle = self.Model:GetAttribute("MaxThrottleSpeed") --Cache since this will be used in inital thrust and drag calculations.

	--Calculate thrust force
	local vy0 = self.Mass * gravity --Base velocity in Y axis since gravity is acting on the Y-axis, so this value unlike X and Z axes is not 0
	local currentSpeed = self.Model.Main.AssemblyLinearVelocity.Magnitude --Used to determine how strong certain things such as audio and drag in response to speed changes
	local throttleForce = self.Mass * maxThrottle * (self.ThrustThrottle / 100) --Cap thrust force to the max throttle speed

	local ThrustForce = Vector3.new(
		-- -sin(y) counteracts force loss during yaw rotations
		--Without this correction, the drone would be pushing along the old world axis, not the current direction.
		--sin is used rather than cos since there is no need to correct it if drone is roughly facing Z axis (corresponding to 2d Y in yaw coordinates)
		-- cos(z) allows forward tilt to make the normally upward thrust force go forward 
		--e.g. when z=0/pi radians, cos(z)=0, no forward thrust, otherwise some forward thrust is applied
		throttleForce*-math.cos(math.rad(self.Model.Main.Orientation.Z))*math.sin(math.rad(self.Model.Main.Orientation.Y)),
		-- Gravity force acts as a base; 
		-- cos(x) reduces magnitude of thrust force in Y axis; 
		--e.g. when x=0/pi radians; cos(x)=1: full upward thrust; when x=0.5pi/1.5pi radians; cos(x)=0: no thrust
		(vy0+throttleForce)*math.cos(math.rad(self.Model.Main.Orientation.X)),
		-- sin(x) performs same function as cos(z) but for the z axis
		--e.g. when x=0/pi radians, sin(x)=0, no forward thrust, otherwise some forward thrust is applied
		-- cos(y) counteracts force loss during yaw rotations
		--Without this correction, the drone would be pushing along the old world axis, not the current direction.
		--cos is used rather than sin since there is no need to correct it if drone is roughly facing X axis (corresponding to 2d X in yaw coordinates)
		throttleForce*math.sin(math.rad(self.Model.Main.Orientation.X)*math.cos(math.rad(self.Model.Main.Orientation.Y)))
	)
	local DragForce = Vector3.zero --Store as a zero vector initially so it only is calculated when the drone is moving

	--Calculate drag force
	if currentSpeed > 0 then
		--Cd*r*V^2/x*A is simplified to  Cd*oDir*V^2
		--Get drag coefficient based on max speed and mass
		local dragFactor = (self.Mass * maxThrottle) / (maxThrottle^2)
		--Negate speed direction to counter thrust force
		local dragVector = -self.Model.Main.AssemblyLinearVelocity.Unit
		--Used to change drag magnitude; since it follows the speed squared, it allows for a smooth capping of the drone velocity 
		local cs2 = currentSpeed^2
		DragForce = dragVector * dragFactor * cs2 --Attach calculations to drag vector
	end

	-- Handle thrust force and throttle adjustments; decay is called every frame for smooth and gradual stop of forces
	self:DecayThrottle("Thrust")

	--Asjust thrust force based on input strength and drag; Adding drag rather than applying no force after max velocity is reached allows for smooth mixing of motion inputs
	self.Model.Main.Thrust.Force = ThrustForce + DragForce
	--Adjust throttle sound accordingly since its speed is based on the speed of the thrust
	self.Model.Main.Throttle.PlaybackSpeed = currentSpeed/(maxThrottle/10) 

	--Calculate rotational forces
	local maxPitchSpeed = self.Model:GetAttribute("MaxPitchSpeed")
	local targetPitchSpeed = maxPitchSpeed * (self.PitchThrottle/100) * dt

	local maxYawSpeed = self.Model:GetAttribute("MaxYawSpeed")
	local targetYawSpeed = maxYawSpeed * (self.YawThrottle/100) * dt

	local maxRollSpeed = self.Model:GetAttribute("MaxRollSpeed")
	local targetRollSpeed = maxRollSpeed * (self.RollThrottle/100) * dt

	--Handle Axis decay; decay is called every frame for smooth and gradual stop of forces
	self:DecayThrottle("Pitch")
	self:DecayThrottle("Yaw")
	self:DecayThrottle("Roll")

	--Simulate torque by multiplying to align orientation cf
	self.Model.Main.AlignOrientation.CFrame *= CFrame.Angles(math.rad(targetPitchSpeed),math.rad(targetYawSpeed),math.rad(targetRollSpeed))

	-- Update UI for speed and throttle percentage
	self:UpdateUI()
end

--Called in the input handler so it can check on whether the player is ready and is able to use the drone rather than calling it in this script 
function Drone:BindInputs()
	if not self:DoesExist() then Player.PlayerScripts.InputHandler:SetAttribute("InputMode","Normal") return end --Safety check since earlier version had issues with drones flinging when it was initalized.
	--Stick camera to drone camera
	Camera.CameraType = Enum.CameraType.Scriptable
	Camera.CameraSubject = self.Model.Main 
	--Enable HUD
	UI.Enabled = true
	--Disable backpack UI to avoid tool bugs
	game:GetService("StarterGui"):SetCoreGuiEnabled(Enum.CoreGuiType.Backpack,false)

	--Disable default mobile controls if on mobile
	if UIS.TouchEnabled then
		game:GetService("GuiService").TouchControlsEnabled = false 
		UI.ExitNotice.Visible = false --Disable keyboard input guide for better mobile view
	end

	--Update camera cframe whenever drone moves; It is stuck to the front camera attachment rather than the main attachment that is centered.
	RS:BindToRenderStep("droneCamera",Enum.RenderPriority.Camera.Value-1,function()
		if not self:DoesExist() then return end --Stop moving if drone does not exist
		Camera.CFrame = self.Model.Main.Camera.WorldCFrame
	end)

	--Wrapper function that allows for input key to begin moving drone in its respective direction and axis when active and begin decaying when inactive
	local function adjustAxis(d,a)
		return function(_actionName,inputState,_i)
			if inputState == Enum.UserInputState.Begin then
				self:AdjustAxis(d,a)
			elseif inputState == Enum.UserInputState.End then
				self:AdjustAxis(0,a)
			end
		end
	end

	--Wrapper function that returns input to normal mode
	local function onExitDrone() 
		Player:WaitForChild("PlayerScripts"):WaitForChild("InputHandler"):SetAttribute("InputMode","Normal")  --Clear inputs in handler
	end

	--Left Y controls thrust, Left X controls yaw; Strength minimum is 0.2 for consistency
	local function onStickLeft(actionName, inputState, inputObject,joyStickStrength)
		-- Only respond during movement
		if not inputObject then return end

		self.ThrustMagnitude = math.abs(joyStickStrength.Y)
		--Thrust upward when joystick is up, otherwise downward
		if joyStickStrength.Y > 0.2 then
			self:AdjustAxis(1,"Thrust")
		elseif joyStickStrength.Y < -0.2 then
			self:AdjustAxis(-1,"Thrust")
		else
			self.ThrustMagnitude = 1
			self:AdjustAxis(0,"Thrust")
		end
		
		--Turn left when joystick is left, otherwise right
		self.YawMagnitude = math.abs(joyStickStrength.X)
		if joyStickStrength.X > 0.2 then
			self:AdjustAxis(1,"Yaw")
		elseif joyStickStrength.X < -0.2 then
			self:AdjustAxis(-1,"Yaw")
		else
			self.YawMagnitude = 1
			self:AdjustAxis(0,"Yaw")
		end
	end

	--Right X controls pitch, Right Y controls roll; Strength minimum is 0.2 for consistency
	local function onStickRight(actionName, inputState, inputObject,joyStickStrength)
		-- Only respond during movement
		if not inputObject then return end
		
		--Pitch down when joystick is up, otherwise up
		self.PitchMagntiude = math.abs(joyStickStrength.Y)
		if joyStickStrength.Y > 0.2 then
			self:AdjustAxis(-1,"Pitch")
		elseif joyStickStrength.Y < -0.2 then
			self:AdjustAxis(1,"Pitch")
		else
			self.PitchMagntiude = 1
			self:AdjustAxis(0,"Pitch")
		end
		
		--Roll left when joystick is left, otherwise right
		self.RollMagnitude = math.abs(joyStickStrength.X)
		if joyStickStrength.X > 0.2 then
			self:AdjustAxis(1,"Roll")
		elseif joyStickStrength.X < -0.2 then
			self:AdjustAxis(-1,"Roll")
		else
			self.RollMagnitude = 1
			self:AdjustAxis(0,"Roll")
		end
	end

	--Loop through keyboard motion inputs
	for action, data in pairs(keyboardMotionInputs) do
		local d, axis, key = unpack(data)
		local handler = adjustAxis(d,axis)
		CAS:BindAction(action, handler, false, key)
	end
	CAS:BindAction("exitDrone",onExitDrone,false,Enum.KeyCode.X)

	MobileInput.BindInput("exitDrone",onExitDrone,UDim2.new(0,50,0,50),UDim2.new(0.5,0,1,-50),"X","") --Bottom center of screen
	MobileInput.BindInputJoyStick("stickLeft",onStickLeft,UDim2.new(0,65,0,65),UDim2.new(0.3,0,0.5,0),UDim2.new(0.3,0,0.65,0)) --Left of screen
	MobileInput.BindInputJoyStick("stickRight",onStickRight,UDim2.new(0,65,0,65),UDim2.new(0.3,0,0.5,0),UDim2.new(0.6,0,0.65,0)) --Right of screen
end

--Called in the input handler so it can make the necessary preparations for a graceful cleanup; 
--Otherwise, player may not return to normal inputs when this is called in necessary scenario such as drone not existing
function Drone:Clear()
	--Clenup events
	--Return network ownership to server
	RepStore.Remotes.SetDroneOperator:FireServer(self.Model,false) --Return network ownership back to server so it can handle the physics for now.
	RS:UnbindFromRenderStep("droneCamera") --Stop updating camera
	UI.Enabled = false --Disable HUD
	--Allow player to rotate camera again.
	Camera.CameraType = Enum.CameraType.Custom
	if Player.Character then --Return camera control to character if it exists, otherwise, roblox will do this already when it loads.
		Camera.CameraSubject = Player.Character.Humanoid
	end

	--Halt drone movement if it still exists, will fall down naturally since client cannot control it
	if self:DoesExist() then
		self.Model.Main.Throttle:Stop() --Stop playing audio so players cannot listen to it
	end

	--Enable mobile controls if necessary
	if UIS.TouchEnabled then
		game:GetService("GuiService").TouchControlsEnabled = true
	end
	--Backpack can be re-enabled now
	game:GetService("StarterGui"):SetCoreGuiEnabled(Enum.CoreGuiType.Backpack,true)
	--Unbind inputs
	for action, _ in pairs(keyboardMotionInputs) do
		CAS:UnbindAction(action)
	end
	CAS:UnbindAction("exitDrone")
	
	--Remove joy stick inputs
	MobileInput.UnbindInput("exitDrone")
	MobileInput.UnbindInput("stickLeft")
	MobileInput.UnbindInput("stickRight")
end

return Drone
