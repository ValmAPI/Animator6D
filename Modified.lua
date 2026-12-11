if getgenv().Animator6DLoadedPro then return end
getgenv().Animator6DLoadedPro = true

local Environment = getgenv()

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Player = Players.LocalPlayer
local Character = Player.Character or Player.CharacterAdded:Wait()
local Humanoid = Character:WaitForChild("Humanoid")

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

local LocalAssetCache = {}
local FullModel = nil
local CurrentAnimation = nil
local AntiFlingConnection = nil
local AnimationStates = setmetatable({}, { __mode = "k" })

pcall(function()
	FullModel = game:GetObjects("rbxassetid://107495486817639")[1]
end)

local R6Map = {
	["Head"] = "Neck",
	["Torso"] = "RootJoint",
	["Right Arm"] = "Right Shoulder",
	["Left Arm"] = "Left Shoulder",
	["Right Leg"] = "Right Hip",
	["Left Leg"] = "Left Hip"
}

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
				local Weight = math.clamp(Pose.Weight, 0, 1)

				Entry.Data[Pose.Name] = CFrame.new():Lerp(Pose.CFrame, Weight)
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
		local AnimationScript = Char:FindFirstChild("Animate")

		AnimationStates[Char] = {
			Script = AnimationScript,
			WasDisabled = AnimationScript and AnimationScript.Disabled
		}
	end

	pcall(function()
		for _, Track in ipairs(CharHumanoid:GetPlayingAnimationTracks()) do
			Track:Stop(0)
		end
	end)

	local AnimationScript = Char:FindFirstChild("Animate")

	if AnimationScript then
		AnimationScript.Disabled = true
	end
end

local function RestoreDefaultAnimations(Char)
	local State = AnimationStates[Char]

	if not State then
		return
	end

	if State.Script and State.Script.Parent then
		pcall(function()
			State.Script.Disabled = State.WasDisabled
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
	Self.Looped = Self.DefaultLooped

	Self.Map, Self.Lower = BuildMotorMap(Rig)

	Self.Time = Sequence[1].Time
	Self.StartTime = Sequence[1].Time
	Self.EndTime = Sequence[#Sequence].Time
	Self.Length = math.max(Self.EndTime - Self.StartTime, 0)

	Self.Speed = 1
	Self.Playing = false
	Self.Connection = nil
	Self.SavedC0 = {}
	Self.PoseMotors = {}

	for _, Motor in pairs(Self.Map) do
		Self.SavedC0[Motor] = Motor.C0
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
			Alpha = math.clamp((Time - Previous.Time) / Difference, 0, 1)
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

		local OriginalC0 = Self.SavedC0[Motor]

		if OriginalC0 and Motor.Parent then
			local Transform = From:Lerp(To, Alpha)

			pcall(function()
				Motor.C0 = OriginalC0 * Transform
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

	if Loop == nil then
		Self.Looped = Self.DefaultLooped
	else
		Self.Looped = Loop == true
	end

	Self.Time = Self.StartTime

	if Self.Length <= 0 then
		Self:Apply(Self.StartTime)
		return
	end

	Self.Connection = RunService.Heartbeat:Connect(function(Dt)
		if not Self.Playing then
			return
		end

		Self.Time += Dt * Self.Speed

		local Ended = false

		if Self.Time > Self.EndTime or Self.Time < Self.StartTime then
			if Self.Looped then
				Self.Time = Self.StartTime + ((Self.Time - Self.StartTime) % Self.Length)
			else
				Self.Time = self and Self.Speed < 0 and Self.StartTime or Self.EndTime
				Ended = true
			end
		end

		Self:Apply(Self.Time)

		if Ended then
			Self:Stop(true, true)
		end
	end)
end

function AnimPlayer.Stop(Self, Restore, RestoreAnimations)
	Self.Playing = false

	if Self.Connection then
		Self.Connection:Disconnect()
		Self.Connection = nil
	end

	if Restore ~= false then
		for Motor, OriginalC0 in pairs(Self.SavedC0) do
			pcall(function()
				if Motor.Parent then
					Motor.C0 = OriginalC0
				end
			end)
		end
	else
		for _, Motor in pairs(Self.PoseMotors) do
			pcall(function()
				if Motor.Parent then
					Motor.Transform = CFrame.new()
				end
			end)
		end
	end

	if RestoreAnimations ~= false then
		RestoreDefaultAnimations(Self.Rig)
	end

	if CurrentAnimation == Self then
		CurrentAnimation = nil
		Environment.currentAnimator6D = nil
	end
end

local function StartAntiFling(Char)
	if AntiFlingConnection then
		AntiFlingConnection:Disconnect()
		AntiFlingConnection = nil
	end

	AntiFlingConnection = RunService.Heartbeat:Connect(function()
		if not Config.AntiFling or Character ~= Char then
			return
		end

		local Root = Char:FindFirstChild("HumanoidRootPart")

		if not Root then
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

		if not IsFlinging then
			return
		end

		for _, Part in ipairs(Char:GetDescendants()) do
			if Part:IsA("BasePart") then
				pcall(function()
					Part.AssemblyLinearVelocity = Vector3.zero
					Part.AssemblyAngularVelocity = Vector3.zero
				end)
			end
		end
	end)
end

local function SetupCharacter(NewCharacter)
	if CurrentAnimation then
		CurrentAnimation:Stop(true, true)
	end

	Character = NewCharacter
	Humanoid = Character:WaitForChild("Humanoid")

	StartAntiFling(Character)
end

Player.CharacterAdded:Connect(SetupCharacter)

Player.CharacterRemoving:Connect(function(RemovedCharacter)
	if Character ~= RemovedCharacter then
		return
	end

	if CurrentAnimation then
		CurrentAnimation:Stop(true, true)
	end

	if AntiFlingConnection then
		AntiFlingConnection:Disconnect()
		AntiFlingConnection = nil
	end
end)

StartAntiFling(Character)

Environment.Animator6D = function(IdOrInstance, Speed, Looped)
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

	local Animation = AnimPlayer.New(Character, Keyframes)

	if not Animation then
		return
	end

	if CurrentAnimation then
		CurrentAnimation:Stop(true, false)
	end

	DisableDefaultAnimations(Character)

	CurrentAnimation = Animation
	Environment.currentAnimator6D = Animation

	Animation:Play(Speed or 1, Looped)
end

Environment.Animator6DStop = function()
	if CurrentAnimation then
		CurrentAnimation:Stop(true, true)
		CurrentAnimation = nil
		Environment.currentAnimator6D = nil
	elseif Environment.currentAnimator6D then
		pcall(function()
			Environment.currentAnimator6D:Stop(true, true)
		end)

		Environment.currentAnimator6D = nil
	end
end

Environment.Animator6DAntiFling = function(Enabled)
	Config.AntiFling = Enabled == true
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

pcall(function()
	game:GetService("StarterGui"):SetCore("SendNotification", {
		Title = "Animator6D Pro V4.6",
		Text = "Modified version by diffrent_.,
		Duration = 5
	})
end)
