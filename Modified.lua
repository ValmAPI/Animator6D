
local Environment = (getgenv and getgenv()) or shared

if Environment.Animator6DShutdown then
	pcall(Environment.Animator6DShutdown)
end

Environment.Animator6DLoadedPro = true

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Player = Players.LocalPlayer

local Config = Environment.Animator6DConfig

if type(Config) ~= "table" then
	Config = {}
	Environment.Animator6DConfig = Config
end

if type(Config.AntiFling) ~= "boolean" then
	Config.AntiFling = true
end

if type(Config.AntiFlingVelocity) ~= "number" or Config.AntiFlingVelocity <= 0 then
	Config.AntiFlingVelocity = 120
end

if type(Config.AntiFlingAngularVelocity) ~= "number" or Config.AntiFlingAngularVelocity <= 0 then
	Config.AntiFlingAngularVelocity = 100
end

if type(Config.AntiVoid) ~= "boolean" then
	Config.AntiVoid = true
end

if type(Config.AntiVoidMargin) ~= "number" or Config.AntiVoidMargin < 0 then
	Config.AntiVoidMargin = 35
end

local LocalAssetCache = {}
local FullModel = nil
local CurrentCharacter = nil
local CurrentHumanoid = nil
local CurrentAnimation = nil
local AntiFlingConnection = nil
local AntiVoidConnection = nil
local LastSafeCFrame = nil
local LastSafeCharacter = nil
local CharacterDiedConnection = nil
local CharacterConnections = {}
local CharacterGeneration = 0
local CharacterClearing = setmetatable({}, {
	__mode = "k"
})
local TargetCharacter = Config.TargetCharacter

if typeof(TargetCharacter) ~= "Instance" or not TargetCharacter.Parent then
	TargetCharacter = nil
end

if not TargetCharacter and Player.Character and Player.Character.Name == "GelatekReanimate" then
	TargetCharacter = Player.Character
	Config.TargetCharacter = TargetCharacter
end

local function GetTargetCharacter()
	local ConfiguredCharacter = Config.TargetCharacter

	if typeof(ConfiguredCharacter) == "Instance" and ConfiguredCharacter.Parent then
		TargetCharacter = ConfiguredCharacter
	end

	if TargetCharacter and TargetCharacter.Parent then
		return TargetCharacter
	end

	if Player then
		return Player.Character
	end

	return nil
end

local AnimationStates = setmetatable({}, {
	__mode = "k"
})

local R6Map = {
	["Head"] = "Neck",
	["Torso"] = "RootJoint",
	["Right Arm"] = "Right Shoulder",
	["Left Arm"] = "Left Shoulder",
	["Right Leg"] = "Right Hip",
	["Left Leg"] = "Left Hip"
}

pcall(function()
	FullModel = game:GetObjects("rbxassetid://107495486817639")[1]
end)

local function Disconnect(Connection)
	if Connection then
		pcall(function()
			Connection:Disconnect()
		end)
	end
end

local function DisconnectCharacterConnections()
	for _, Connection in ipairs(CharacterConnections) do
		Disconnect(Connection)
	end

	table.clear(CharacterConnections)

	Disconnect(CharacterDiedConnection)
	CharacterDiedConnection = nil
end

local function ResolveKeyframeSequence(Source)
	if typeof(Source) ~= "Instance" then
		return nil
	end

	if Source:IsA("KeyframeSequence") then
		return Source
	end

	return Source:FindFirstChildWhichIsA("KeyframeSequence", true)
end

local function LoadLocalAsset(Id)
	Id = tostring(Id):gsub("^rbxassetid://", "")

	if not Id:match("^%d+$") then
		return nil
	end

	if LocalAssetCache[Id] then
		return LocalAssetCache[Id]
	end

	if FullModel then
		local Found

		if FullModel.Name == Id then
			Found = FullModel
		else
			Found = FullModel:FindFirstChild(Id, true)
		end

		if Found then
			LocalAssetCache[Id] = Found
			return Found
		end
	end

	local Success, Object = pcall(function()
		return game:GetObjects("rbxassetid://" .. Id)[1]
	end)

	if Success and Object then
		LocalAssetCache[Id] = Object
		return Object
	end

	return nil
end

local function ConvertToTable(Keyframes)
	Keyframes = ResolveKeyframeSequence(Keyframes)

	if not Keyframes then
		return nil, false
	end

	local Sequence = {}

	for _, Frame in ipairs(Keyframes:GetKeyframes()) do
		local Entry = {
			Time = Frame.Time,
			Data = {}
		}

		for _, Pose in ipairs(Frame:GetDescendants()) do
			if Pose:IsA("Pose") and Pose.Weight > 0 then
				Entry.Data[Pose.Name] = CFrame.new():Lerp(
					Pose.CFrame,
					math.clamp(Pose.Weight, 0, 1)
				)
			end
		end

		table.insert(Sequence, Entry)
	end

	table.sort(Sequence, function(A, B)
		return A.Time < B.Time
	end)

	return Sequence, Keyframes.Loop
end

local function BuildMotorMap(Rig)
	local Map = {}
	local Lower = {}

	local function AddMotorKey(Key, Motor)
		if type(Key) ~= "string" or Key == "" then
			return
		end

		if not Map[Key] then
			Map[Key] = Motor
		end

		local LowerKey = string.lower(Key)

		if not Lower[LowerKey] then
			Lower[LowerKey] = Motor
		end
	end

	for _, Motor in ipairs(Rig:GetDescendants()) do
		if Motor:IsA("Motor6D") then
			AddMotorKey(Motor.Name, Motor)

			local Part0 = Motor.Part0
			local Part1 = Motor.Part1

			if Part0 then
				AddMotorKey(Part0.Name, Motor)
			end

			if Part1 then
				AddMotorKey(Part1.Name, Motor)
			end
		end
	end

	return Map, Lower
end

local function FindMotor(PoseName, Map, Lower)
	local Match = R6Map[PoseName] or PoseName

	return Map[Match]
		or Lower[string.lower(Match)]
		or Map[PoseName]
		or Lower[string.lower(PoseName)]
end

local function StopAnimatorTracks(Animator)
	local Success, Tracks = pcall(function()
		return Animator:GetPlayingAnimationTracks()
	end)

	if not Success then
		return
	end

	for _, Track in ipairs(Tracks) do
		pcall(function()
			Track:Stop(0)
		end)
	end
end

local function RegisterAnimator(Char, Animator, State)
	if not Animator or not Animator:IsA("Animator") then
		return
	end

	State.AnimatorConnections = State.AnimatorConnections or {}

	if not State.AnimatorConnections[Animator] then
		local Success, Connection = pcall(function()
			return Animator.AnimationPlayed:Connect(function(Track)
				pcall(function()
					Track:Stop(0)
				end)
			end)
		end)

		if Success and Connection then
			State.AnimatorConnections[Animator] = Connection
		end
	end

	StopAnimatorTracks(Animator)
end

local function DisableAnimateScript(Object, State)
	if not Object:IsA("LocalScript") or string.lower(Object.Name) ~= "animate" then
		return
	end

	if State.Scripts[Object] == nil then
		State.Scripts[Object] = Object.Disabled
	end

	pcall(function()
		Object.Disabled = true
	end)
end

local function DisableDefaultAnimations(Char)
	local CharHumanoid = Char:FindFirstChildOfClass("Humanoid")

	if not CharHumanoid then
		return
	end

	local State = AnimationStates[Char]

	if not State then
		State = {
			Scripts = {},
			AnimatorConnections = {},
			DescendantConnection = nil
		}

		AnimationStates[Char] = State

		State.DescendantConnection = Char.DescendantAdded:Connect(function(Object)
			if Object:IsA("Animator") then
				RegisterAnimator(Char, Object, State)
			elseif Object:IsA("LocalScript") then
				DisableAnimateScript(Object, State)
			end
		end)
	end

	for _, Object in ipairs(Char:GetDescendants()) do
		if Object:IsA("Animator") then
			RegisterAnimator(Char, Object, State)
		elseif Object:IsA("LocalScript") then
			DisableAnimateScript(Object, State)
		elseif Object:IsA("Motor6D") then
			pcall(function()
				Object.Transform = CFrame.new()
			end)
		end
	end

	local Animator = CharHumanoid:FindFirstChildOfClass("Animator")

	if Animator then
		RegisterAnimator(Char, Animator, State)
	end
end

local function RestoreDefaultAnimations(Char, RestoreScripts)
	local State = AnimationStates[Char]

	if not State then
		return
	end

	Disconnect(State.DescendantConnection)

	for _, Connection in pairs(State.AnimatorConnections or {}) do
		Disconnect(Connection)
	end

	if RestoreScripts ~= false then
		for Script, WasDisabled in pairs(State.Scripts) do
			if Script and Script.Parent then
				pcall(function()
					Script.Disabled = WasDisabled
				end)
			end
		end
	end

	AnimationStates[Char] = nil
end

local AnimPlayer = {}
AnimPlayer.__index = AnimPlayer

function AnimPlayer.RefreshMotors(Self)
	local Map, Lower = BuildMotorMap(Self.Rig)
	local PoseMotors = {}

	for _, Frame in ipairs(Self.Sequence) do
		for Joint in pairs(Frame.Data) do
			local Motor = FindMotor(Joint, Map, Lower)

			if Motor then
				PoseMotors[Joint] = Motor

				if Self.SavedTransforms[Motor] == nil then
					Self.SavedTransforms[Motor] = Motor.Transform
				end

				if Self.SavedEnabled[Motor] == nil then
					Self.SavedEnabled[Motor] = Motor.Enabled
				end
			end
		end
	end

	Self.Map = Map
	Self.Lower = Lower
	Self.PoseMotors = PoseMotors

	return next(PoseMotors) ~= nil
end

function AnimPlayer.New(Rig, Keyframes)
	local Success, Sequence, SequenceLoop = pcall(ConvertToTable, Keyframes)

	if not Success or not Sequence or #Sequence == 0 then
		return nil
	end

	local Self = setmetatable({}, AnimPlayer)

	Self.Rig = Rig
	Self.Humanoid = Rig:FindFirstChildOfClass("Humanoid")
	Self.Sequence = Sequence
	Self.DefaultLooped = SequenceLoop == true
	Self.Looped = true
	Self.StartTime = Sequence[1].Time
	Self.EndTime = Sequence[#Sequence].Time
	Self.Length = math.max(Self.EndTime - Self.StartTime, 0)
	Self.Time = Self.StartTime
	Self.Speed = 1
	Self.Playing = false
	Self.Stopped = false
	Self.Connection = nil
	Self.BindingName = "Animator6D_" .. string.gsub(tostring(Self), "[^%w]", "")
	Self.SavedTransforms = {}
	Self.SavedEnabled = {}
	Self.PoseMotors = {}

	if not Self:RefreshMotors() then
		return nil
	end

	Self.DescendantAddedConnection = Rig.DescendantAdded:Connect(function(Object)
		if Object:IsA("Motor6D") then
			task.defer(function()
				if Self.Playing and not Self.Stopped and Self.Rig.Parent then
					pcall(Self.RefreshMotors, Self)
				end
			end)
		end
	end)

	Self.DescendantRemovingConnection = Rig.DescendantRemoving:Connect(function(Object)
		if Object:IsA("Motor6D") then
			task.defer(function()
				if Self.Playing and not Self.Stopped and Self.Rig.Parent then
					pcall(Self.RefreshMotors, Self)
				end
			end)
		end
	end)

	return Self
end

function AnimPlayer.Apply(Self, Time)
	local Previous = Self.Sequence[1]
	local NextFrame = nil

	for Index = 1, #Self.Sequence do
		local Frame = Self.Sequence[Index]

		if Frame.Time <= Time then
			Previous = Frame
		else
			NextFrame = Frame
			break
		end
	end

	local Alpha = 0

	if NextFrame then
		local Difference = NextFrame.Time - Previous.Time

		if Difference > 0 then
			Alpha = math.clamp(
				(Time - Previous.Time) / Difference,
				0,
				1
			)
		end
	end

	for Joint, Motor in pairs(Self.PoseMotors) do
		local From = Previous.Data[Joint]
		local To = NextFrame and NextFrame.Data[Joint] or From

		if not From then
			From = To or CFrame.new()
		end

		if not To then
			To = From
		end

		if Motor and Motor.Parent and Motor:IsDescendantOf(Self.Rig) then
			local Transform = From:Lerp(To, Alpha)

			pcall(function()
				if not Motor.Enabled then
					Motor.Enabled = true
				end

				Motor.Transform = Transform
			end)
		end
	end
end

function AnimPlayer.Play(Self, Speed, Loop)
	if Self.Playing or Self.Stopped then
		return
	end

	Self.Playing = true
	Self.Speed = tonumber(Speed) or 1
	Self.Looped = Loop == nil and true or Loop == true
	Self.Time = Self.Speed < 0 and Self.EndTime or Self.StartTime

	local function Step(DeltaTime)
		if not Self.Playing then
			return
		end

		local Humanoid = Self.Humanoid

		if Self.Rig ~= CurrentCharacter
			or not Self.Rig.Parent
			or not Humanoid
			or not Humanoid.Parent
			or Humanoid.Health <= 0 then
			Self:Stop(true, false)
			return
		end

		local Success = pcall(function()
			if Self.Length <= 0 or Self.Speed == 0 then
				Self:Apply(Self.Time)
				return
			end

			local NewTime = Self.Time + DeltaTime * Self.Speed
			local Ended = false

			if Self.Speed >= 0 and NewTime > Self.EndTime then
				if Self.Looped then
					NewTime = Self.StartTime + ((NewTime - Self.StartTime) % Self.Length)
				else
					NewTime = Self.EndTime
					Ended = true
				end
			elseif Self.Speed < 0 and NewTime < Self.StartTime then
				if Self.Looped then
					NewTime = Self.EndTime - ((Self.StartTime - NewTime) % Self.Length)
				else
					NewTime = Self.StartTime
					Ended = true
				end
			end

			Self.Time = NewTime
			Self:Apply(NewTime)

			if Ended then
				Self:Stop(true, true)
			end
		end)

		if not Success then
			Self:Stop(true, false)
		end
	end

	if Self.Length <= 0 or Self.Speed == 0 then
		Step(0)
		return
	end

	local Bound = pcall(function()
		RunService:BindToRenderStep(
			Self.BindingName,
			Enum.RenderPriority.Last.Value + 50,
			Step
		)
	end)

	if not Bound then
		Self.Connection = RunService.PreSimulation:Connect(Step)
	end
end

function AnimPlayer.Stop(Self, RestoreTransforms, RestoreAnimate)
	if Self.Stopped then
		return
	end

	Self.Stopped = true
	Self.Playing = false

	Disconnect(Self.Connection)
	Self.Connection = nil

	pcall(function()
		RunService:UnbindFromRenderStep(Self.BindingName)
	end)

	Disconnect(Self.DescendantAddedConnection)
	Disconnect(Self.DescendantRemovingConnection)
	Self.DescendantAddedConnection = nil
	Self.DescendantRemovingConnection = nil

	if RestoreTransforms ~= false then
		for Motor, OriginalTransform in pairs(Self.SavedTransforms) do
			pcall(function()
				if Motor.Parent then
					Motor.Transform = OriginalTransform
				end

				local OriginalEnabled = Self.SavedEnabled[Motor]

				if Motor.Parent and OriginalEnabled ~= nil then
					Motor.Enabled = OriginalEnabled
				end
			end)
		end
	end

	if RestoreAnimate ~= false then
		RestoreDefaultAnimations(Self.Rig)
	end

	if CurrentAnimation == Self then
		CurrentAnimation = nil
		Environment.currentAnimator6D = nil
	end
end

local function StopAntiFling()
	Disconnect(AntiFlingConnection)
	AntiFlingConnection = nil
end

local function StartAntiFling(Char)
	StopAntiFling()

	AntiFlingConnection = RunService.Heartbeat:Connect(function()
		if not Config.AntiFling then
			return
		end

		if CurrentCharacter ~= Char then
			return
		end

		local Root = Char:FindFirstChild("HumanoidRootPart")
		local CharHumanoid = Char:FindFirstChildOfClass("Humanoid")

		if not Root or not CharHumanoid or CharHumanoid.Health <= 0 then
			return
		end

		local Success, LinearVelocity, AngularVelocity = pcall(function()
			return Root.AssemblyLinearVelocity, Root.AssemblyAngularVelocity
		end)

		if not Success then
			return
		end

		local IsFlinging =
			LinearVelocity.Magnitude >= Config.AntiFlingVelocity
			or AngularVelocity.Magnitude >= Config.AntiFlingAngularVelocity

		if IsFlinging then
			pcall(function()
				Root.AssemblyLinearVelocity = Vector3.zero
				Root.AssemblyAngularVelocity = Vector3.zero
			end)
		end
	end)
end

local function StopAntiVoid()
	Disconnect(AntiVoidConnection)
	AntiVoidConnection = nil
	LastSafeCFrame = nil
	LastSafeCharacter = nil
end

local function StartAntiVoid(Char, CharHumanoid)
	StopAntiVoid()

	local Root = Char:FindFirstChild("HumanoidRootPart") or Char:WaitForChild("HumanoidRootPart", 10)

	if not Root then
		return
	end

	LastSafeCharacter = Char
	LastSafeCFrame = Root.CFrame

	AntiVoidConnection = RunService.Heartbeat:Connect(function()
		if not Config.AntiVoid then
			return
		end

		if CurrentCharacter ~= Char then
			return
		end

		if not Root.Parent or not CharHumanoid.Parent or CharHumanoid.Health <= 0 then
			return
		end

		local VoidHeight = workspace.FallenPartsDestroyHeight
		local RescueHeight = VoidHeight + Config.AntiVoidMargin

		if Root.Position.Y <= RescueHeight then
			if LastSafeCharacter == Char and LastSafeCFrame then
				local Success = pcall(function()
					Root.CFrame = LastSafeCFrame + Vector3.new(0, 4, 0)
					Root.AssemblyLinearVelocity = Vector3.zero
					Root.AssemblyAngularVelocity = Vector3.zero
					CharHumanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
				end)

				if Success then
					LastSafeCFrame = Root.CFrame
				end
			end

			return
		end

		if CharHumanoid.FloorMaterial ~= Enum.Material.Air then
			LastSafeCFrame = Root.CFrame
			LastSafeCharacter = Char
		end
	end)
end

local function ClearCharacter(Char, RestoreScripts)
	if CurrentCharacter ~= Char or CharacterClearing[Char] then
		return
	end

	CharacterClearing[Char] = true
	CharacterGeneration += 1

	if CurrentAnimation then
		CurrentAnimation:Stop(true, false)
	end

	RestoreDefaultAnimations(Char, RestoreScripts ~= false)
	StopAntiFling()
	StopAntiVoid()
	DisconnectCharacterConnections()

	if TargetCharacter == Char then
		TargetCharacter = nil
	end

	if Config.TargetCharacter == Char then
		Config.TargetCharacter = nil
	end

	CurrentCharacter = nil
	CurrentHumanoid = nil
end

local function BindCharacter(NewCharacter)
	local ConfiguredCharacter = Config.TargetCharacter

	if typeof(ConfiguredCharacter) == "Instance" and ConfiguredCharacter.Parent then
		TargetCharacter = ConfiguredCharacter
	end

	if TargetCharacter and not TargetCharacter.Parent then
		TargetCharacter = nil
		Config.TargetCharacter = nil
	end

	if TargetCharacter and TargetCharacter.Parent and NewCharacter ~= TargetCharacter then
		return
	end

	if not NewCharacter or not NewCharacter.Parent then
		return
	end

	if NewCharacter.Name == "GelatekReanimate" then
		TargetCharacter = NewCharacter
		Config.TargetCharacter = NewCharacter
	end

	if CurrentCharacter and CurrentCharacter ~= NewCharacter then
		ClearCharacter(CurrentCharacter, true)
	end

	CharacterGeneration += 1

	local Generation = CharacterGeneration

	if CurrentAnimation then
		CurrentAnimation:Stop(true, false)
	end

	StopAntiFling()
	StopAntiVoid()
	DisconnectCharacterConnections()

	CurrentCharacter = NewCharacter
	CurrentHumanoid = nil

	task.spawn(function()
		local NewHumanoid = NewCharacter:FindFirstChildOfClass("Humanoid")
			or NewCharacter:WaitForChild("Humanoid", 10)

		if not NewHumanoid then
			return
		end

		if Generation ~= CharacterGeneration or CurrentCharacter ~= NewCharacter then
			return
		end

		if not NewCharacter.Parent or NewHumanoid.Health <= 0 then
			ClearCharacter(NewCharacter, false)
			return
		end

		CurrentHumanoid = NewHumanoid

		StartAntiFling(NewCharacter)
		StartAntiVoid(NewCharacter, NewHumanoid)

		CharacterDiedConnection = NewHumanoid.Died:Connect(function()
			ClearCharacter(NewCharacter, false)
		end)

		table.insert(CharacterConnections, NewHumanoid.HealthChanged:Connect(function(Health)
			if Health <= 0 then
				ClearCharacter(NewCharacter, false)
			end
		end))

		table.insert(CharacterConnections, NewCharacter.AncestryChanged:Connect(function(_, Parent)
			if Parent == nil then
				ClearCharacter(NewCharacter, true)
			end
		end))
	end)
end

local CharacterAddedConnection = Player.CharacterAdded:Connect(function(NewCharacter)
	local ConfiguredCharacter = Config.TargetCharacter

	if typeof(ConfiguredCharacter) == "Instance"
		and ConfiguredCharacter.Parent
		and NewCharacter ~= ConfiguredCharacter then
		return
	end

	BindCharacter(NewCharacter)
end)

local CharacterRemovingConnection = Player.CharacterRemoving:Connect(function(RemovedCharacter)
	if RemovedCharacter == CurrentCharacter then
		ClearCharacter(RemovedCharacter, true)
	end
end)

local InitialCharacter = GetTargetCharacter()

if InitialCharacter then
	BindCharacter(InitialCharacter)
end

Environment.Animator6D = function(IdOrInstance, Speed, Looped)
	local Char = GetTargetCharacter()

	if not Char or Char ~= CurrentCharacter or not Char.Parent then
		return false, "No active character is bound"
	end

	local CharHumanoid = Char:FindFirstChildOfClass("Humanoid")

	if not CharHumanoid or CharHumanoid.Health <= 0 then
		return false, "Character is not alive"
	end

	local Keyframes

	if typeof(IdOrInstance) == "Instance" then
		Keyframes = ResolveKeyframeSequence(IdOrInstance)
	else
		local Asset = LoadLocalAsset(IdOrInstance)

		if Asset then
			Keyframes = ResolveKeyframeSequence(Asset)
		end
	end

	if not Keyframes then
		return false, "Animation asset could not be loaded as a KeyframeSequence"
	end

	if CurrentAnimation then
		CurrentAnimation:Stop(true, false)
	end

	DisableDefaultAnimations(Char)

	local Success, Animation = pcall(AnimPlayer.New, Char, Keyframes)

	if not Success or not Animation then
		RestoreDefaultAnimations(Char, true)
		return false, Success and "Animation has no matching Motor6D poses" or tostring(Animation)
	end

	CurrentAnimation = Animation
	Environment.currentAnimator6D = Animation

	Animation:Play(Speed or 1, Looped)

	return true, Animation
end

Environment.Animator6DStop = function()
	if CurrentAnimation then
		CurrentAnimation:Stop(true, true)
		return true
	end

	return false
end

Environment.Animator6DAntiFling = function(Enabled)
	Config.AntiFling = Enabled == true
end

Environment.Animator6DAntiVoid = function(Enabled)
	Config.AntiVoid = Enabled == true
end

Environment.Animator6DSetAntiVoidMargin = function(Margin)
	Margin = tonumber(Margin)

	if Margin and Margin >= 0 then
		Config.AntiVoidMargin = Margin
	end
end

Environment.Animator6DSetAntiFlingLimits = function(LinearVelocity, AngularVelocity)
	LinearVelocity = tonumber(LinearVelocity)
	AngularVelocity = tonumber(AngularVelocity)

	if LinearVelocity and LinearVelocity > 0 then
		Config.AntiFlingVelocity = LinearVelocity
	end

	if AngularVelocity and AngularVelocity > 0 then
		Config.AntiFlingAngularVelocity = AngularVelocity
	end
end

Environment.Animator6DShutdown = function()
	CharacterGeneration += 1

	if CurrentAnimation then
		CurrentAnimation:Stop(true, true)
	end

	StopAntiFling()
	StopAntiVoid()
	DisconnectCharacterConnections()

	Disconnect(CharacterAddedConnection)
	Disconnect(CharacterRemovingConnection)

	CurrentCharacter = nil
	CurrentHumanoid = nil
	CurrentAnimation = nil

	Environment.currentAnimator6D = nil
	Environment.Animator6DLoadedPro = nil
	Environment.Animator6D = nil
	Environment.Animator6DStop = nil
	Environment.Animator6DAntiFling = nil
	Environment.Animator6DSetAntiFlingLimits = nil
	Environment.Animator6DAntiVoid = nil
	Environment.Animator6DSetAntiVoidMargin = nil
	Environment.Animator6DShutdown = nil
end

pcall(function()
	game:GetService("StarterGui"):SetCore("SendNotification", {
		Title = "Animator6D Pro V4.7",
		Text = "Modified by diffrent_. himself bois",
		Duration = 5
	})
end)
