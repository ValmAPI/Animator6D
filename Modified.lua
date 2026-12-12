-- Call me.

local Environment = getgenv()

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

	for _, Motor in ipairs(Rig:GetDescendants()) do
		if Motor:IsA("Motor6D") then
			Map[Motor.Name] = Motor
			Lower[string.lower(Motor.Name)] = Motor
		end
	end

	return Map, Lower
end

local function FindMotor(PoseName, Map, Lower)
	local Match = R6Map[PoseName] or PoseName

	return Map[Match] or Lower[string.lower(Match)]
end

local function DisableDefaultAnimations(Char)
	local CharHumanoid = Char:FindFirstChildOfClass("Humanoid")

	if not CharHumanoid then
		return
	end

	if not AnimationStates[Char] then
		local Animate = Char:FindFirstChild("Animate")

		AnimationStates[Char] = {
			Animate = Animate,
			WasDisabled = Animate and Animate.Disabled
		}
	end

	local State = AnimationStates[Char]
	local Animator = CharHumanoid:FindFirstChildOfClass("Animator")

	if Animator then
		for _, Track in ipairs(Animator:GetPlayingAnimationTracks()) do
			pcall(function()
				Track:Stop(0)
			end)
		end
	end

	for _, Object in ipairs(Char:GetDescendants()) do
		if Object:IsA("Motor6D") then
			pcall(function()
				Object.Transform = CFrame.new()
			end)
		end
	end

	if State.Animate and State.Animate.Parent then
		pcall(function()
			State.Animate.Disabled = true
		end)
	end
end

local function RestoreDefaultAnimations(Char)
	local State = AnimationStates[Char]

	if not State then
		return
	end

	if State.Animate and State.Animate.Parent then
		pcall(function()
			State.Animate.Disabled = State.WasDisabled
		end)
	end

	AnimationStates[Char] = nil
end

local AnimPlayer = {}
AnimPlayer.__index = AnimPlayer

function AnimPlayer.New(Rig, Keyframes)
	local Success, Sequence, SequenceLoop = pcall(ConvertToTable, Keyframes)

	if not Success or not Sequence or #Sequence == 0 then
		return nil
	end

	local Self = setmetatable({}, AnimPlayer)

	Self.Rig = Rig
	Self.Sequence = Sequence
	Self.DefaultLooped = SequenceLoop == true
	Self.Looped = true

	Self.Map, Self.Lower = BuildMotorMap(Rig)

	Self.StartTime = Sequence[1].Time
	Self.EndTime = Sequence[#Sequence].Time
	Self.Length = math.max(Self.EndTime - Self.StartTime, 0)

	Self.Time = Self.StartTime
	Self.Speed = 1
	Self.Playing = false
	Self.Connection = nil

	Self.SavedTransforms = {}
	Self.PoseMotors = {}

	for _, Motor in pairs(Self.Map) do
		Self.SavedTransforms[Motor] = Motor.Transform
	end

	for _, Frame in ipairs(Sequence) do
		for Joint in pairs(Frame.Data) do
			local Motor = FindMotor(Joint, Self.Map, Self.Lower)

			if Motor then
				Self.PoseMotors[Joint] = Motor
			end
		end
	end

	if next(Self.PoseMotors) == nil then
		return nil
	end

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

		local OriginalTransform = Self.SavedTransforms[Motor]

		if OriginalTransform and Motor.Parent then
			local Transform = From:Lerp(To, Alpha)

			pcall(function()
				Motor.Transform = Transform
			end)
		end
	end
end

function AnimPlayer.Play(Self, Speed, Loop)
	if Self.Playing then
		return
	end

	Self.Playing = true
	Self.Speed = tonumber(Speed) or 1
	Self.Looped = Loop == nil and true or Loop == true
	Self.Time = Self.Speed < 0 and Self.EndTime or Self.StartTime

	if Self.Length <= 0 or Self.Speed == 0 then
		Self:Apply(Self.Time)
		return
	end

	Self.Connection = RunService.PreSimulation:Connect(function(Dt)
		if not Self.Playing then
			return
		end

		if Self.Rig ~= CurrentCharacter or not Self.Rig.Parent then
			Self:Stop(true, false)
			return
		end

		local NewTime = Self.Time + Dt * Self.Speed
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
end

function AnimPlayer.Stop(Self, RestoreTransforms, RestoreAnimate)
	Self.Playing = false

	Disconnect(Self.Connection)
	Self.Connection = nil

	if RestoreTransforms ~= false then
		for Motor, OriginalTransform in pairs(Self.SavedTransforms) do
			pcall(function()
				if Motor.Parent then
					Motor.Transform = OriginalTransform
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

local NativeAnimationPlayer = {}
NativeAnimationPlayer.__index = NativeAnimationPlayer

function NativeAnimationPlayer.New(Rig, Animator, AnimationObject)
	local Success, Track = pcall(function()
		return Animator:LoadAnimation(AnimationObject)
	end)

	if not Success or not Track then
		pcall(function()
			AnimationObject:Destroy()
		end)
		return nil
	end

	local Self = setmetatable({}, NativeAnimationPlayer)

	Self.Rig = Rig
	Self.Track = Track
	Self.AnimationObject = AnimationObject
	Self.Playing = false
	Self.StoppedConnection = nil

	Self.StoppedConnection = Track.Stopped:Connect(function()
		Self.Playing = false

		Disconnect(Self.StoppedConnection)
		Self.StoppedConnection = nil

		pcall(function()
			Track:Destroy()
		end)

		pcall(function()
			AnimationObject:Destroy()
		end)

		if CurrentAnimation == Self then
			CurrentAnimation = nil
			Environment.currentAnimator6D = nil
			RestoreDefaultAnimations(Self.Rig)
		end
	end)

	return Self
end

function NativeAnimationPlayer.Play(Self, Speed, Loop)
	if not Self.Track then
		return false
	end

	local Success = pcall(function()
		Self.Track.Looped = Loop == nil and true or Loop == true
		Self.Track.Priority = Enum.AnimationPriority.Action4
		Self.Track:Play(0, 1, tonumber(Speed) or 1)
	end)

	if not Success then
		Self:Stop()
		return false
	end

	Self.Playing = true
	return true
end

function NativeAnimationPlayer.Stop(Self)
	Self.Playing = false

	Disconnect(Self.StoppedConnection)
	Self.StoppedConnection = nil

	if Self.Track then
		pcall(function()
			Self.Track:Stop(0)
		end)

		pcall(function()
			Self.Track:Destroy()
		end)

		Self.Track = nil
	end

	if Self.AnimationObject then
		pcall(function()
			Self.AnimationObject:Destroy()
		end)

		Self.AnimationObject = nil
	end

	if CurrentAnimation == Self then
		CurrentAnimation = nil
		Environment.currentAnimator6D = nil
	end
end

local function GetNativeAnimationId(Source)
	local Value

	if typeof(Source) == "Instance" then
		if not Source:IsA("Animation") then
			return nil
		end

		Value = Source.AnimationId
	else
		Value = Source
	end

	local Text = tostring(Value or "")

	return Text:match("rbxassetid://(%d+)")
		or Text:match("[?&]id=(%d+)")
		or Text:match("^%s*(%d+)%s*$")
end

local function CreateNativeAnimation(Rig, Animator, Source)
	local AnimationId = GetNativeAnimationId(Source)

	if not AnimationId then
		return nil
	end

	local AnimationObject = Instance.new("Animation")
	AnimationObject.AnimationId = "rbxassetid://" .. AnimationId

	return NativeAnimationPlayer.New(Rig, Animator, AnimationObject)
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

		if CurrentCharacter ~= Char or Player.Character ~= Char then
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

		if CurrentCharacter ~= Char or Player.Character ~= Char then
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

local function ClearCharacter(Char)
	if CurrentCharacter ~= Char then
		return
	end

	CharacterGeneration += 1

	if CurrentAnimation then
		CurrentAnimation:Stop(true, true)
	end

	RestoreDefaultAnimations(Char)
	StopAntiFling()
	StopAntiVoid()
	DisconnectCharacterConnections()

	CurrentCharacter = nil
	CurrentHumanoid = nil
end

local function BindCharacter(NewCharacter)
	if CurrentCharacter and CurrentCharacter ~= NewCharacter then
		ClearCharacter(CurrentCharacter)
	end

	CharacterGeneration += 1

	local Generation = CharacterGeneration

	if CurrentAnimation then
		CurrentAnimation:Stop(true, true)
	end

	StopAntiFling()
	DisconnectCharacterConnections()

	CurrentCharacter = NewCharacter
	CurrentHumanoid = nil

	task.spawn(function()
		local NewHumanoid = NewCharacter:WaitForChild("Humanoid", 10)

		if not NewHumanoid then
			return
		end

		if Generation ~= CharacterGeneration or CurrentCharacter ~= NewCharacter then
			return
		end

		CurrentHumanoid = NewHumanoid

		StartAntiFling(NewCharacter)
		StartAntiVoid(NewCharacter, NewHumanoid)

		CharacterDiedConnection = NewHumanoid.Died:Connect(function()
			ClearCharacter(NewCharacter)
		end)

		table.insert(CharacterConnections, NewCharacter.AncestryChanged:Connect(function(_, Parent)
			if Parent == nil then
				ClearCharacter(NewCharacter)
			end
		end))
	end)
end

local CharacterAddedConnection = Player.CharacterAdded:Connect(BindCharacter)

local CharacterRemovingConnection = Player.CharacterRemoving:Connect(function(RemovedCharacter)
	ClearCharacter(RemovedCharacter)
end)

if Player.Character then
	BindCharacter(Player.Character)
end

Environment.Animator6D = function(IdOrInstance, Speed, Looped)
	local Char = CurrentCharacter

	if not Char or Char ~= Player.Character then
		return
	end

	local CharHumanoid = Char:FindFirstChildOfClass("Humanoid")

	if not CharHumanoid or CharHumanoid.Health <= 0 then
		return
	end

	local NativeAnimator = CharHumanoid:FindFirstChildOfClass("Animator")
	local NativeAnimation

	if NativeAnimator and NativeAnimator.Parent == CharHumanoid then
		NativeAnimation = CreateNativeAnimation(Char, NativeAnimator, IdOrInstance)
	end

	if NativeAnimation then
		if CurrentAnimation then
			CurrentAnimation:Stop(true, false)
		end

		DisableDefaultAnimations(Char)

		CurrentAnimation = NativeAnimation
		Environment.currentAnimator6D = NativeAnimation

		if NativeAnimation:Play(Speed or 1, Looped) then
			return
		end

		if CurrentAnimation == NativeAnimation then
			CurrentAnimation = nil
			Environment.currentAnimator6D = nil
		end

		RestoreDefaultAnimations(Char)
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
		return
	end

	if CurrentAnimation then
		CurrentAnimation:Stop(true, false)
	end

	DisableDefaultAnimations(Char)

	local Animation = AnimPlayer.New(Char, Keyframes)

	if not Animation then
		RestoreDefaultAnimations(Char)
		return
	end

	CurrentAnimation = Animation
	Environment.currentAnimator6D = Animation

	Animation:Play(Speed or 1, Looped)
end
Environment.Animator6DStop = function()
	if CurrentAnimation then
		CurrentAnimation:Stop(true, true)
	end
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
