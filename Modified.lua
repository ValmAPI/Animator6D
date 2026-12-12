-- yoo wsp

local Environment = getgenv()

if Environment.Animator6DShutdown then
	pcall(Environment.Animator6DShutdown)
end

Environment.Animator6DLoadedPro = true

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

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
	head = "neck",
	torso = "rootjoint",
	humanoidrootpart = "rootjoint",
	root = "rootjoint",
	lowertorso = "rootjoint",
	uppertorso = "rootjoint",
	rightarm = "rightshoulder",
	rightupperarm = "rightshoulder",
	rightlowerarm = "rightshoulder",
	righthand = "rightshoulder",
	leftarm = "leftshoulder",
	leftupperarm = "leftshoulder",
	leftlowerarm = "leftshoulder",
	lefthand = "leftshoulder",
	rightleg = "righthip",
	rightupperleg = "righthip",
	rightlowerleg = "righthip",
	rightfoot = "righthip",
	leftleg = "lefthip",
	leftupperleg = "lefthip",
	leftlowerleg = "lefthip",
	leftfoot = "lefthip"
}

local R6PosePriority = {
	lowertorso = 3,
	uppertorso = 2,
	rightupperarm = 3,
	leftupperarm = 3,
	rightlowerarm = 2,
	leftlowerarm = 2,
	righthand = 1,
	lefthand = 1,
	rightupperleg = 3,
	leftupperleg = 3,
	rightlowerleg = 2,
	leftlowerleg = 2,
	rightfoot = 1,
	leftfoot = 1,
	humanoidrootpart = 1
}

local function NormalizePoseName(Name)
	return string.lower(tostring(Name or "")):gsub("[^%w]", "")
end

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
		local FrameTime = tonumber(Frame.Time)

		if FrameTime and FrameTime == FrameTime and FrameTime >= 0 and FrameTime < math.huge then
			local Entry = {
				Time = FrameTime,
				Data = {}
			}

			for _, Pose in ipairs(Frame:GetDescendants()) do
				if Pose:IsA("Pose") then
					local Weight = tonumber(Pose.Weight) or 1

					if Weight > 0 then
						local EasingStyle = "Linear"
						local EasingDirection = "InOut"

						pcall(function()
							EasingStyle = Pose.EasingStyle.Name
							EasingDirection = Pose.EasingDirection.Name
						end)

						Entry.Data[Pose.Name] = {
							CFrame = CFrame.identity:Lerp(Pose.CFrame, math.clamp(Weight, 0, 1)),
							EasingStyle = EasingStyle,
							EasingDirection = EasingDirection
						}
					end
				end
			end

			table.insert(Sequence, Entry)
		end
	end

	table.sort(Sequence, function(A, B)
		return A.Time < B.Time
	end)

	return Sequence, Keyframes.Loop == true
end

local function BuildMotorMap(Rig)
	local Map = {}
	local Lower = {}

	for _, Motor in ipairs(Rig:GetDescendants()) do
		if Motor:IsA("Motor6D") then
			local MotorName = NormalizePoseName(Motor.Name)

			Map[MotorName] = Motor
			Lower[string.lower(Motor.Name)] = Motor

			if Motor.Part1 then
				local PartName = NormalizePoseName(Motor.Part1.Name)

				if not Map[PartName] then
					Map[PartName] = Motor
				end
			end
		end
	end

	return Map, Lower
end

local function FindMotor(PoseName, Map, Lower)
	local NormalizedName = NormalizePoseName(PoseName)
	local Match = R6Map[NormalizedName] or NormalizedName

	return Map[Match] or Lower[string.lower(tostring(PoseName or ""))]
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

	if not Success then
		return nil, tostring(Sequence)
	end

	if type(Sequence) ~= "table" or #Sequence == 0 then
		return nil, "The KeyframeSequence contains no usable keyframes"
	end

	local Self = setmetatable({}, AnimPlayer)

	Self.Rig = Rig
	Self.Sequence = Sequence
	Self.DefaultLooped = true
	Self.Looped = Self.DefaultLooped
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
	local PoseStats = {}

	for _, Motor in pairs(Self.Map) do
		Self.SavedTransforms[Motor] = Motor.Transform
	end

	for _, Frame in ipairs(Sequence) do
		for Joint in pairs(Frame.Data) do
			local Motor = FindMotor(Joint, Self.Map, Self.Lower)

			if Motor then
				local MotorStats = PoseStats[Motor]

				if not MotorStats then
					MotorStats = {}
					PoseStats[Motor] = MotorStats
				end

				local Stats = MotorStats[Joint]

				if not Stats then
					local JointName = NormalizePoseName(Joint)
					local MotorName = NormalizePoseName(Motor.Name)
					local PartName = Motor.Part1 and NormalizePoseName(Motor.Part1.Name) or ""
					local Priority = JointName == MotorName and 3
						or JointName == PartName and 2
						or R6PosePriority[JointName]
						or 1

					Stats = {
						Count = 0,
						Priority = Priority
					}

					MotorStats[Joint] = Stats
				end

				Stats.Count += 1
			end
		end
	end

	for Motor, MotorStats in pairs(PoseStats) do
		local BestJoint = nil
		local BestPriority = -1
		local BestCount = -1

		for Joint, Stats in pairs(MotorStats) do
			if Stats.Priority > BestPriority
				or (Stats.Priority == BestPriority and Stats.Count > BestCount) then
				BestJoint = Joint
				BestPriority = Stats.Priority
				BestCount = Stats.Count
			end
		end

		if BestJoint then
			Self.PoseMotors[Motor] = BestJoint
		end
	end

	if next(Self.PoseMotors) == nil then
		return nil, "No animation poses match this rig's Motor6D joints"
	end

	return Self
end

local function GetEasedAlpha(Alpha, PoseData)
	local StyleName = PoseData and PoseData.EasingStyle or "Linear"
	local DirectionName = PoseData and PoseData.EasingDirection or "InOut"

	if StyleName == "Constant" then
		return 0
	end

	if StyleName == "CubicV2" then
		StyleName = "Cubic"
	end

	local Style = Enum.EasingStyle[StyleName] or Enum.EasingStyle.Linear
	local Direction = Enum.EasingDirection[DirectionName] or Enum.EasingDirection.InOut
	local Success, Value = pcall(function()
		return TweenService:GetValue(Alpha, Style, Direction)
	end)

	return Success and Value or Alpha
end

function AnimPlayer.Apply(Self, Time)
	for Motor, Joint in pairs(Self.PoseMotors) do
		local FromPose = nil
		local ToPose = nil
		local FromTime = nil
		local ToTime = nil

		for _, Frame in ipairs(Self.Sequence) do
			local PoseData = Frame.Data[Joint]

			if PoseData then
				if Frame.Time <= Time then
					FromPose = PoseData
					FromTime = Frame.Time
				elseif not ToPose then
					ToPose = PoseData
					ToTime = Frame.Time
					break
				end
			end
		end

		local Transform = nil

		if FromPose and ToPose and ToTime > FromTime then
			local Alpha = math.clamp((Time - FromTime) / (ToTime - FromTime), 0, 1)
			Alpha = GetEasedAlpha(Alpha, FromPose)
			Transform = FromPose.CFrame:Lerp(ToPose.CFrame, Alpha)
		elseif FromPose then
			Transform = FromPose.CFrame
		elseif ToPose then
			Transform = Self.SavedTransforms[Motor]
		end

		if Transform and Motor.Parent then
			pcall(function()
				Motor.Transform = Transform
			end)
		end
	end
end

function AnimPlayer.Play(Self, Speed, Loop)
	if Self.Playing then
		return true
	end

	local PlaySpeed = tonumber(Speed) or 1

	if PlaySpeed ~= PlaySpeed or PlaySpeed == math.huge or PlaySpeed == -math.huge then
		PlaySpeed = 1
	end

	Self.Speed = PlaySpeed
	Self.Looped = Loop == nil and Self.DefaultLooped or Loop == true
	Self.Time = Self.Speed < 0 and Self.EndTime or Self.StartTime

	Self:Apply(Self.Time)

	if Self.Length <= 0 then
		Self.Playing = false
		return true
	end

	Self.Playing = true

	if Self.Speed == 0 then
		return true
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

	return true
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

	if not Success then
		local LoadError = tostring(Track)
		pcall(function()
			AnimationObject:Destroy()
		end)
		return nil, LoadError
	end

	if not Track then
		pcall(function()
			AnimationObject:Destroy()
		end)
		return nil, "Animator did not return an AnimationTrack"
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

		Self.Track = nil
		Self.AnimationObject = nil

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
		return false, "AnimationTrack is unavailable"
	end

	local PlaySpeed = tonumber(Speed) or 1

	if PlaySpeed ~= PlaySpeed or PlaySpeed == math.huge or PlaySpeed == -math.huge then
		PlaySpeed = 1
	end

	local Success, PlayError = pcall(function()
		Self.Track.Looped = Loop == nil and true or Loop == true
		Self.Track.Priority = Enum.AnimationPriority.Action4
		Self.Track:Play(0, 1, PlaySpeed)
	end)

	if not Success then
		Self:Stop(false, false)
		return false, tostring(PlayError)
	end

	Self.Playing = true
	return true
end

function NativeAnimationPlayer.Stop(Self, RestoreTransforms, RestoreAnimate)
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

	if RestoreAnimate ~= false then
		RestoreDefaultAnimations(Self.Rig)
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
		return false, "Character is not ready"
	end

	local CharHumanoid = Char:FindFirstChildOfClass("Humanoid")

	if not CharHumanoid or CharHumanoid.Health <= 0 then
		return false, "Character Humanoid is unavailable"
	end

	local NativeAnimator = CharHumanoid:FindFirstChildOfClass("Animator")
	local NativeAnimation
	local NativeError = nil

	if NativeAnimator and NativeAnimator.Parent == CharHumanoid then
		local AnimationId = GetNativeAnimationId(IdOrInstance)

		if AnimationId then
			local AnimationObject = Instance.new("Animation")
			AnimationObject.AnimationId = "rbxassetid://" .. AnimationId
			NativeAnimation, NativeError = NativeAnimationPlayer.New(Char, NativeAnimator, AnimationObject)
		end
	end

	if NativeAnimation then
		if CurrentAnimation then
			CurrentAnimation:Stop(true, false)
		end

		DisableDefaultAnimations(Char)

		CurrentAnimation = NativeAnimation
		Environment.currentAnimator6D = NativeAnimation

		local Started, StartError = NativeAnimation:Play(Speed or 1, Looped)

		if Started then
			return true, NativeAnimation
		end

		NativeAnimation:Stop(false, false)
		RestoreDefaultAnimations(Char)
		NativeError = StartError
	end

	local Keyframes = nil
	local LoadError = nil

	if typeof(IdOrInstance) == "Instance" then
		Keyframes = ResolveKeyframeSequence(IdOrInstance)
	else
		local Asset = LoadLocalAsset(IdOrInstance)

		if Asset then
			Keyframes = ResolveKeyframeSequence(Asset)
		end
	end

	if not Keyframes then
		return false, NativeError or LoadError or "Could not find a KeyframeSequence for this animation"
	end

	if CurrentAnimation then
		CurrentAnimation:Stop(true, false)
	end

	DisableDefaultAnimations(Char)

	local Animation, AnimationError = AnimPlayer.New(Char, Keyframes)

	if not Animation then
		RestoreDefaultAnimations(Char)
		return false, AnimationError or "Animation contains no compatible poses"
	end

	CurrentAnimation = Animation
	Environment.currentAnimator6D = Animation

	local Started, StartError = Animation:Play(Speed or 1, Looped)

	if not Started then
		Animation:Stop(true, true)
		return false, StartError or "Animation playback could not start"
	end

	return true, Animation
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
