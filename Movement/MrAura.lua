return function()
    local Module = {}
    local Players = game:GetService("Players")
    local TweenService = game:GetService("TweenService")
    local Debris = game:GetService("Debris")
    local ContextActions = ContextActions
    local Gold = Color3.fromRGB(255, 211, 48)
    local Bright = Color3.fromRGB(255, 239, 116)
    local Hum = nil
    local Root = nil
    local Torso = nil
    local Joints = {}
    local Aura = nil
    local Spark = nil
    local Light = nil
    local Glow = nil
    local PalmOn = true
    local SurgeOn = false
    local Phase = 0
    local Alive = false

    Module.Name = "Mr Aura"
    Module.InternalName = "MR_AURA"
    Module.Description = "Golden aura, a hand resting against the head, and flowing movement. Q: Aura Pulse, E: Aura Surge, R: Palm Pose."
    Module.Assets = {}

    local function GetJoint(Part, Name)
        if not Part then
            return nil
        end
        return Part:FindFirstChild(Name)
    end

    local function Pulse()
        if not Root or not Root.Parent then
            return
        end
        if Spark then
            Spark:Emit(SurgeOn and 90 or 55)
        end
        local Ball = Instance.new("Part")
        Ball.Name = "MrAuraPulse"
        Ball.Shape = Enum.PartType.Ball
        Ball.Material = Enum.Material.Neon
        Ball.Color = Gold
        Ball.Transparency = 0.52
        Ball.Size = Vector3.new(1.2, 1.2, 1.2)
        Ball.Anchored = true
        Ball.CanCollide = false
        Ball.CanTouch = false
        Ball.CanQuery = false
        Ball.CastShadow = false
        Ball.CFrame = Root.CFrame
        Ball.Parent = workspace
        local Tween = TweenService:Create(Ball, TweenInfo.new(0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
            Size = Vector3.new(13, 13, 13),
            Transparency = 1
        })
        Tween:Play()
        Debris:AddItem(Ball, 0.8)
    end

    local function SetSurge(Value)
        SurgeOn = Value == nil and not SurgeOn or not not Value
        if Spark then
            Spark.Rate = SurgeOn and 78 or 28
        end
        if Light then
            Light.Brightness = SurgeOn and 3.2 or 1.35
            Light.Range = SurgeOn and 24 or 15
        end
        if Glow then
            Glow.FillTransparency = SurgeOn and 0.7 or 0.86
            Glow.OutlineTransparency = SurgeOn and 0.04 or 0.22
        end
    end

    local function SetPalm(Value)
        PalmOn = Value == nil and not PalmOn or not not Value
    end

    Module.Init = function(Figure)
        Hum = Figure:FindFirstChildOfClass("Humanoid")
        Root = Figure:FindFirstChild("HumanoidRootPart")
        Torso = Figure:FindFirstChild("Torso")
        if not Hum or not Root or not Torso then
            error("Mr Aura requires an R6 character")
        end

        Joints.Root = GetJoint(Root, "RootJoint")
        Joints.Neck = GetJoint(Torso, "Neck")
        Joints.RightShoulder = GetJoint(Torso, "Right Shoulder")
        Joints.LeftShoulder = GetJoint(Torso, "Left Shoulder")
        Joints.RightHip = GetJoint(Torso, "Right Hip")
        Joints.LeftHip = GetJoint(Torso, "Left Hip")

        Aura = Instance.new("Attachment")
        Aura.Name = "MrAuraAttachment"
        Aura.Position = Vector3.new(0, 0.2, 0)
        Aura.Parent = Root

        Spark = Instance.new("ParticleEmitter")
        Spark.Name = "MrAuraParticles"
        Spark.Texture = "rbxasset://textures/particles/sparkles_main.dds"
        Spark.Color = ColorSequence.new(Gold, Bright)
        Spark.LightEmission = 0.9
        Spark.LightInfluence = 0
        Spark.Rate = 28
        Spark.Lifetime = NumberRange.new(0.55, 1.25)
        Spark.Speed = NumberRange.new(0.45, 2.1)
        Spark.Acceleration = Vector3.new(0, 1.8, 0)
        Spark.SpreadAngle = Vector2.new(180, 180)
        Spark.Rotation = NumberRange.new(0, 360)
        Spark.RotSpeed = NumberRange.new(-100, 100)
        Spark.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.12),
            NumberSequenceKeypoint.new(0.45, 0.2),
            NumberSequenceKeypoint.new(1, 0)
        })
        Spark.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.12),
            NumberSequenceKeypoint.new(0.8, 0.35),
            NumberSequenceKeypoint.new(1, 1)
        })
        Spark.Parent = Aura

        Light = Instance.new("PointLight")
        Light.Name = "MrAuraLight"
        Light.Color = Gold
        Light.Brightness = 1.35
        Light.Range = 15
        Light.Shadows = false
        Light.Parent = Root

        Glow = Instance.new("Highlight")
        Glow.Name = "MrAuraGlow"
        Glow.Adornee = Figure
        Glow.FillColor = Gold
        Glow.OutlineColor = Bright
        Glow.FillTransparency = 0.86
        Glow.OutlineTransparency = 0.22
        Glow.DepthMode = Enum.HighlightDepthMode.Occluded
        Glow.Parent = Figure

        PalmOn = true
        SurgeOn = false
        Phase = 0
        Alive = true
        SetSurge(false)

        ContextActions:BindAction("Animator6D_MrAuraPulse", function(_, State)
            if State == Enum.UserInputState.Begin then
                Pulse()
            end
        end, true, Enum.KeyCode.Q)

        ContextActions:SetTitle("Animator6D_MrAuraPulse", "Q")

        ContextActions:BindAction("Animator6D_MrAuraSurge", function(_, State)
            if State == Enum.UserInputState.Begin then
                SetSurge()
            end
        end, true, Enum.KeyCode.E)

        ContextActions:SetTitle("Animator6D_MrAuraSurge", "E")

        ContextActions:BindAction("Animator6D_MrAuraPalm", function(_, State)
            if State == Enum.UserInputState.Begin then
                SetPalm()
            end
        end, true, Enum.KeyCode.R)

        ContextActions:SetTitle("Animator6D_MrAuraPalm", "R")
    end

    Module.Update = function(DeltaTime, Figure)
        if not Alive or not Hum or not Root or not Torso then
            return
        end
        if not Root.Parent or not Torso.Parent then
            return
        end

        local Velocity = Root.AssemblyLinearVelocity
        local FlatSpeed = Vector3.new(Velocity.X, 0, Velocity.Z).Magnitude
        local Air = Hum.FloorMaterial == Enum.Material.Air
        local Moving = FlatSpeed > 0.8 and not Air
        local Rate = Moving and math.clamp(FlatSpeed / 7, 0.8, 2.6) or 0.65
        Phase += math.clamp(DeltaTime, 0, 0.05) * Rate * 7

        local Wave = math.sin(Phase)
        local Bounce = Moving and math.abs(math.sin(Phase * 2)) * 0.045 or math.sin(Phase * 0.55) * 0.018
        local Swing = Moving and Wave * 22 or Wave * 2.5
        local Lean = Moving and math.clamp(-Velocity.X * 0.25, -7, 7) or 0
        local Lift = Air and math.clamp(Velocity.Y * -0.04, -4, 5) or 0
        local Alpha = 1 - math.exp(-13 * math.clamp(DeltaTime, 0, 0.05))

        local Goal = {
            Root = CFrame.new(0, Bounce + Lift * 0.002, 0) * CFrame.Angles(math.rad(Air and -5 or 1.5), 0, math.rad(Lean)),
            Neck = CFrame.Angles(math.rad(-8 + Wave * 1.5), 0, math.rad(-4 + Wave * 1.2)),
            RightShoulder = PalmOn
                and CFrame.new(-0.13, 0.12, -0.16) * CFrame.Angles(math.rad(-32 + Wave * 1.5), math.rad(9), math.rad(-139 + Wave * 1.8))
                or CFrame.Angles(math.rad(-Swing * 0.25), 0, math.rad(-8)),
            LeftShoulder = CFrame.Angles(math.rad(-Swing), 0, math.rad(8)),
            RightHip = CFrame.Angles(math.rad(Swing * 0.72 + (Air and -12 or 0)), 0, 0),
            LeftHip = CFrame.Angles(math.rad(-Swing * 0.72 + (Air and 12 or 0)), 0, 0)
        }

        for Name, Joint in pairs(Joints) do
            local Target = Goal[Name]
            if Joint and Joint.Parent and Target then
                Joint.Transform = Joint.Transform:Lerp(Target, Alpha)
            end
        end

        if Light then
            Light.Brightness = SurgeOn and 3.2 or (1.2 + math.abs(Wave) * 0.25)
        end
    end

    Module.Destroy = function()
        Alive = false
        ContextActions:UnbindAction("Animator6D_MrAuraPulse")
        ContextActions:UnbindAction("Animator6D_MrAuraSurge")
        ContextActions:UnbindAction("Animator6D_MrAuraPalm")
        if Spark then
            Spark.Enabled = false
        end
        for _, Object in ipairs({Spark, Aura, Light, Glow}) do
            if Object then
                pcall(function()
                    Object:Destroy()
                end)
            end
        end
        Spark = nil
        Aura = nil
        Light = nil
        Glow = nil
        Hum = nil
        Root = nil
        Torso = nil
        table.clear(Joints)
    end

    return Module
end