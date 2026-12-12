return function()
    local Module = {}
    local TweenService = game:GetService("TweenService")
    local Gold = Color3.fromRGB(255, 208, 35)
    local PaleGold = Color3.fromRGB(255, 244, 158)
    local Hum = nil
    local Root = nil
    local Torso = nil
    local Head = nil
    local Joints = {}
    local Emitters = {}
    local Rings = {}
    local RingPoints = {}
    local RingBeams = {}
    local Light = nil
    local Glow = nil
    local Palm = true
    local Surge = false
    local Phase = 0
    local Alive = false
    local PulseIndex = 0

    Module.Name = "Mr Aura"
    Module.InternalName = "MR_AURA"
    Module.Description = "Golden aura with a hand resting against the head. Q: Aura Pulse, E: Aura Surge, R: Palm Pose."
    Module.Assets = {}

    local function AddEmitter(Part, Name, Rate, Life, Speed, Size)
        local Attach = Instance.new("Attachment")
        Attach.Name = Name .. "Point"
        Attach.Parent = Part
        local Emitter = Instance.new("ParticleEmitter")
        Emitter.Name = Name
        Emitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
        Emitter.Color = ColorSequence.new(Gold, PaleGold)
        Emitter.LightEmission = 1
        Emitter.LightInfluence = 0
        Emitter.Rate = Rate
        Emitter.Lifetime = NumberRange.new(Life * 0.7, Life * 1.3)
        Emitter.Speed = NumberRange.new(Speed * 0.45, Speed)
        Emitter.Acceleration = Vector3.new(0, 1.6, 0)
        Emitter.Drag = 1.5
        Emitter.SpreadAngle = Vector2.new(180, 180)
        Emitter.Rotation = NumberRange.new(0, 360)
        Emitter.RotSpeed = NumberRange.new(-90, 90)
        Emitter.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0, Size * 0.55),
            NumberSequenceKeypoint.new(0.5, Size),
            NumberSequenceKeypoint.new(1, 0)
        })
        Emitter.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.08),
            NumberSequenceKeypoint.new(0.65, 0.24),
            NumberSequenceKeypoint.new(1, 1)
        })
        Emitter.Parent = Attach
        table.insert(Emitters, Emitter)
        table.insert(Rings, Attach)
        return Emitter
    end

    local function AddRing(Part, Name, Radius, Height, Count)
        local Points = {}
        for Index = 1, Count do
            local Attach = Instance.new("Attachment")
            Attach.Name = Name .. "Point" .. Index
            Attach.Parent = Part
            Points[Index] = Attach
            table.insert(RingPoints, Attach)
        end
        for Index = 1, Count do
            local Beam = Instance.new("Beam")
            Beam.Name = Name .. "Beam" .. Index
            Beam.Attachment0 = Points[Index]
            Beam.Attachment1 = Points[Index % Count + 1]
            Beam.Color = ColorSequence.new(Gold, PaleGold)
            Beam.LightEmission = 1
            Beam.LightInfluence = 0
            Beam.Width0 = 0.055
            Beam.Width1 = 0.055
            Beam.FaceCamera = true
            Beam.Segments = 6
            Beam.Transparency = NumberSequence.new(0.2, 0.55)
            Beam.Parent = Part
            table.insert(RingBeams, Beam)
        end
        table.insert(Rings, {
            Points = Points,
            Radius = Radius,
            Height = Height,
            Offset = math.random() * math.pi * 2,
            Speed = Name == "MrAuraUpper" and -0.7 or 0.9
        })
    end

    local function SetSurge(Value)
        if Value == nil then
            Surge = not Surge
        else
            Surge = not not Value
        end
        local Rate = Surge and 115 or 46
        for _, Emitter in ipairs(Emitters) do
            if Emitter and Emitter.Parent then
                Emitter.Rate = Rate
            end
        end
        if Light then
            Light.Brightness = Surge and 3.8 or 1.7
            Light.Range = Surge and 25 or 17
        end
        if Glow then
            Glow.FillTransparency = Surge and 0.68 or 0.83
            Glow.OutlineTransparency = Surge and 0 or 0.14
        end
        for _, Beam in ipairs(RingBeams) do
            if Beam and Beam.Parent then
                Beam.Width0 = Surge and 0.09 or 0.055
                Beam.Width1 = Surge and 0.09 or 0.055
            end
        end
    end

    local function SetPalm(Value)
        if Value == nil then
            Palm = not Palm
        else
            Palm = not not Value
        end
    end

    local function Pulse()
        if not Root or not Root.Parent then
            return
        end
        PulseIndex += 1
        local Ball = Instance.new("Part")
        Ball.Name = "MrAuraPulse"
        Ball.Shape = Enum.PartType.Ball
        Ball.Material = Enum.Material.Neon
        Ball.Color = Gold
        Ball.Transparency = 0.62
        Ball.Size = Vector3.new(1, 1, 1)
        Ball.Anchored = true
        Ball.CanCollide = false
        Ball.CanTouch = false
        Ball.CanQuery = false
        Ball.CastShadow = false
        Ball.CFrame = Root.CFrame
        Ball.Parent = workspace
        local Mesh = Instance.new("SpecialMesh")
        Mesh.MeshType = Enum.MeshType.Sphere
        Mesh.Parent = Ball
        TweenService:Create(Ball, TweenInfo.new(0.72, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
            Size = Vector3.new(15, 15, 15),
            Transparency = 1
        }):Play()
        task.delay(0.72, function()
            if Ball and Ball.Parent then
                Ball:Destroy()
            end
        end)
        for _, Emitter in ipairs(Emitters) do
            if Emitter and Emitter.Parent then
                Emitter:Emit(Surge and 80 or 45)
            end
        end
    end

    local function GetGoal(Motor, Transform)
        if not Motor or not Motor.Parent or not Motor.Part0 or not Motor.Part1 then
            return Transform
        end
        return Transform
    end

    Module.Init = function(Figure)
        Hum = Figure:FindFirstChildOfClass("Humanoid")
        Root = Figure:FindFirstChild("HumanoidRootPart")
        Torso = Figure:FindFirstChild("Torso")
        Head = Figure:FindFirstChild("Head")
        if not Hum or not Root or not Torso or not Head then
            error("Mr Aura requires an R6 character")
        end

        Joints.Root = Root:FindFirstChild("RootJoint")
        Joints.Neck = Torso:FindFirstChild("Neck")
        Joints.RightShoulder = Torso:FindFirstChild("Right Shoulder")
        Joints.LeftShoulder = Torso:FindFirstChild("Left Shoulder")
        Joints.RightHip = Torso:FindFirstChild("Right Hip")
        Joints.LeftHip = Torso:FindFirstChild("Left Hip")

        table.clear(Emitters)
        table.clear(Rings)
        table.clear(RingPoints)
        table.clear(RingBeams)
        AddEmitter(Root, "MrAuraCore", 46, 0.85, 2.1, 0.5)
        AddEmitter(Torso, "MrAuraBody", 32, 1.1, 1.7, 0.38)
        AddEmitter(Head, "MrAuraCrown", 15, 0.8, 1.25, 0.3)
        AddRing(Root, "MrAuraLower", 1.65, -0.75, 18)
        AddRing(Root, "MrAuraUpper", 1.25, 0.72, 18)

        Light = Instance.new("PointLight")
        Light.Name = "MrAuraLight"
        Light.Color = Gold
        Light.Brightness = 1.7
        Light.Range = 17
        Light.Shadows = false
        Light.Parent = Root

        Glow = Instance.new("Highlight")
        Glow.Name = "MrAuraGlow"
        Glow.Adornee = Figure
        Glow.FillColor = Gold
        Glow.OutlineColor = PaleGold
        Glow.FillTransparency = 0.83
        Glow.OutlineTransparency = 0.14
        Glow.DepthMode = Enum.HighlightDepthMode.Occluded
        Glow.Parent = Figure

        Palm = true
        Surge = false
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
        if not Alive or not Hum or not Root or not Torso or not Head then
            return
        end
        if not Root.Parent or not Torso.Parent or not Head.Parent then
            return
        end

        DeltaTime = math.clamp(DeltaTime, 0, 0.05)
        local Velocity = Root.AssemblyLinearVelocity
        local FlatVelocity = Vector3.new(Velocity.X, 0, Velocity.Z)
        local Speed = FlatVelocity.Magnitude
        local InAir = Hum.FloorMaterial == Enum.Material.Air
        local Moving = Speed > 0.7 and not InAir
        local Running = Speed > 14 and not InAir
        local Rate = Moving and math.clamp(Speed / 5.2, 1.1, 2.9) or 0.85
        Phase += DeltaTime * Rate * (Surge and 10 or 7.4)

        local Wave = math.sin(Phase)
        local Wave2 = math.sin(Phase * 2)
        local Breath = math.sin(Phase * 0.48)
        local Bounce = Moving and math.abs(Wave2) * (Running and 0.075 or 0.045) or Breath * 0.025
        local Swing = Moving and Wave * (Running and 27 or 19) or Breath * 2.2
        local Lean = Moving and math.clamp(-FlatVelocity:Dot(Root.CFrame.RightVector) * 0.32, -9, 9) or 0
        local AirPitch = InAir and math.clamp(-Velocity.Y * 0.1, -12, 12) or 0
        local Blend = 1 - math.exp(-(Surge and 20 or 16) * DeltaTime)

        local RightArm
        if Palm then
            RightArm = CFrame.Angles(
                math.rad(-12 + math.sin(Phase * 0.6) * 2.2),
                math.rad(-8 + math.sin(Phase * 0.4) * 2),
                math.rad(-132 + math.sin(Phase * 0.8) * 2.8)
            )
        else
            RightArm = CFrame.Angles(math.rad(-Swing * 0.18), 0, math.rad(-8 + Wave * 3))
        end

        local Goal = {
            Root = CFrame.new(0, Bounce + (InAir and 0.04 or 0), 0)
                * CFrame.Angles(math.rad(AirPitch + 1.5 + Breath), 0, math.rad(Lean)),
            Neck = CFrame.Angles(
                math.rad(-5 + Breath * 2 + AirPitch * 0.25),
                math.rad(math.sin(Phase * 0.35) * 3),
                math.rad(-Lean * 0.22 + math.sin(Phase * 0.7) * 2)
            ),
            RightShoulder = RightArm,
            LeftShoulder = CFrame.Angles(
                math.rad(-Swing * 0.9 - (InAir and 12 or 0)),
                math.rad(math.sin(Phase * 0.65) * 2),
                math.rad(8 + Swing * 0.16)
            ),
            RightHip = CFrame.Angles(math.rad(Swing * 0.78 + (InAir and -12 or 0)), 0, math.rad(-Lean * 0.1)),
            LeftHip = CFrame.Angles(math.rad(-Swing * 0.78 + (InAir and 12 or 0)), 0, math.rad(-Lean * 0.1))
        }

        for Name, Motor in pairs(Joints) do
            local Target = Goal[Name]
            if Motor and Motor.Parent and Target then
                local Old = Motor.Transform
                Motor.Transform = Old:Lerp(Target, Blend)
            end
        end

        local Time = Phase
        for _, Ring in ipairs(Rings) do
            if Ring.Points then
                local Count = #Ring.Points
                for Index, Attach in ipairs(Ring.Points) do
                    local Angle = ((Index - 1) / Count) * math.pi * 2 + Time * Ring.Speed + Ring.Offset
                    Attach.Position = Vector3.new(math.cos(Angle) * Ring.Radius, Ring.Height + math.sin(Time * 1.7 + Ring.Offset) * 0.08, math.sin(Angle) * Ring.Radius)
                end
            end
        end

        if Light then
            Light.Brightness = (Surge and 3.2 or 1.5) + math.abs(Breath) * 0.35
        end
    end

    Module.Destroy = function()
        Alive = false
        ContextActions:UnbindAction("Animator6D_MrAuraPulse")
        ContextActions:UnbindAction("Animator6D_MrAuraSurge")
        ContextActions:UnbindAction("Animator6D_MrAuraPalm")
        for _, Object in ipairs(Emitters) do
            pcall(function()
                Object.Enabled = false
                if Object.Parent and Object.Parent:IsA("Attachment") then
                    Object.Parent:Destroy()
                else
                    Object:Destroy()
                end
            end)
        end
        for _, Object in ipairs(RingBeams) do
            pcall(function()
                Object:Destroy()
            end)
        end
        for _, Object in ipairs(RingPoints) do
            pcall(function()
                Object:Destroy()
            end)
        end
        for _, Object in ipairs(Rings) do
            if typeof(Object) == "Instance" then
                pcall(function()
                    Object:Destroy()
                end)
            end
        end
        for _, Object in ipairs({Light, Glow}) do
            if Object then
                pcall(function()
                    Object:Destroy()
                end)
            end
        end
        table.clear(Emitters)
        table.clear(Rings)
        table.clear(RingPoints)
        table.clear(RingBeams)
        table.clear(Joints)
        Hum = nil
        Root = nil
        Torso = nil
        Head = nil
        Light = nil
        Glow = nil
    end

    return Module
end