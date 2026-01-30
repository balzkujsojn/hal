repeat task.wait() until game:IsLoaded()
local Players = game:GetService("Players")
repeat task.wait() until Players.LocalPlayer
local player = Players.LocalPlayer

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")
local TeleportService = game:GetService("TeleportService")

local CONFIG = {
    FIRE_RATE = 0.05,
    TOOL_NAME = "Equinox Cannon",
    REMOTE_NAME = "RemoteFunction"
}

-- Ignore enemies list (non-priority enemies that shouldn't be targeted)
local IGNORE_ENEMIES = {
    -- Add any non-priority enemies here that should be ignored
    -- Example: ["EnemyName"] = true
}

-- Priority enemies in order (1 = highest priority)
local PRIORITY_ENEMIES = {
    ["Lord Umberhallow"] = 1,
    ["Lord Umberhallow, The Infernal Insurrectionist"] = 1,  -- Same priority as first phase
    ["Grudgeful Puppet"] = 2
}

-- Place IDs
local SPECIFIC_PLACE_ID = 112802237735950
local AUTOTELEPORT_PLACE_ID = 8811271345

-- Platform position and settings
local PLATFORM_POSITION = Vector3.new(-13, 1079, -277)
local PLATFORM_SIZE = Vector3.new(20, 5, 20)  -- 20x20 platform
local PLATFORM_TELEPORT_HEIGHT = 3  -- Teleport above platform
local PLATFORM_CHECK_INTERVAL = 5  -- Check every 5 seconds (not constantly)
local PLATFORM_RADIUS = 15  -- 15 stud radius from center covers 20x20 platform

-- State management
local State = {
    isRunning = true,
    specialMode = false,
    lastFireTime = 0,
    currentTarget = nil,
    chargeValue = 100,
    bossHasSpawned = false,
    bossCompleted = false,
    playerAlive = true,
    skipSaid = false,
    skipAllSaid = false,
    teleported = false,
    autoTeleportTriggered = false,
    shootingEnabled = true,
    shootingErrors = 0,
    maxShootingErrors = 10,
    platformCreated = false,
    dungeonTeleportAttempts = 0,
    maxDungeonAttempts = 3,
    bossDefeatedTime = 0,
    waitingForTeleport = false,
    lastToolEquipTime = 0,
    toolEquipCooldown = 2,
    teleportTimerStarted = false,
    lastPlatformCheck = 0,
    lastPlayerPosition = nil,
    lastPositionCheck = 0,
    positionCheckInterval = 0.2,
    forcedTeleportInProgress = false,
    bossPhaseOneDefeated = false,
    bossFinalPhaseDefeated = false,
    playerWasOnPlatformLastCheck = true  -- Assume player starts on platform
}

local cache = {
    workspaceChildren = {},
    lastWorkspaceUpdate = 0,
    workspaceUpdateInterval = 0.5,
    lastPriorityCheck = 0
}

-- Simple distance-based platform check
local function isPositionInPlatform(position)
    if not position then return false end
    -- Calculate horizontal distance from platform center (ignore Y difference)
    local horizontalDistance = Vector3.new(position.X, 0, position.Z) - Vector3.new(PLATFORM_POSITION.X, 0, PLATFORM_POSITION.Z)
    return horizontalDistance.Magnitude <= PLATFORM_RADIUS
end

-- Optimized player position getter with caching
local function getCachedPlayerPosition()
    local now = tick()
    if now - State.lastPositionCheck < State.positionCheckInterval and State.lastPlayerPosition then
        return State.lastPlayerPosition
    end
    
    State.lastPositionCheck = now
    local char = player.Character
    if not char then
        State.lastPlayerPosition = nil
        return nil
    end
    
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then
        State.lastPlayerPosition = nil
        return nil
    end
    
    State.lastPlayerPosition = hrp.Position
    return State.lastPlayerPosition
end

-- Helper functions
local function chatMessage(str)
    if type(str) ~= "string" then str = tostring(str) end
    
    if TextChatService.ChatVersion == Enum.ChatVersion.LegacyChatService then
        local events = ReplicatedStorage:FindFirstChild("DefaultChatSystemChatEvents")
        if events then
            local remote = events:FindFirstChild("SayMessageRequest")
            if remote then
                task.spawn(function()
                    pcall(remote.FireServer, remote, str, "All")
                end)
            end
        end
    else
        local channel = TextChatService:FindFirstChild("TextChannels")
        if channel then
            channel = channel:FindFirstChild("RBXGeneral")
            if channel and channel:IsA("TextChannel") then
                task.spawn(function()
                    pcall(channel.SendAsync, channel, str)
                end)
            end
        end
    end
end

local function sendSkipCommands()
    if game.PlaceId ~= SPECIFIC_PLACE_ID then return end
    if State.skipAllSaid then return end
    
    task.spawn(function()
        task.wait(0.5)
        chatMessage("/skipall")
        State.skipAllSaid = true
    end)
end

local function createPlatform()
    if State.platformCreated then return end
    
    local platform = Instance.new("Part")
    platform.Name = "AutoFarmPlatform"
    platform.Size = PLATFORM_SIZE
    platform.Position = PLATFORM_POSITION + Vector3.new(0, PLATFORM_SIZE.Y/2, 0)
    platform.Anchored = true
    platform.CanCollide = true
    platform.Transparency = 0.7
    platform.Color = Color3.fromRGB(255, 100, 0)  -- Halloween orange
    platform.Material = Enum.Material.Neon
    
    local surfaceGui = Instance.new("SurfaceGui", platform)
    surfaceGui.Face = Enum.NormalId.Top
    surfaceGui.AlwaysOnTop = true
    
    local textLabel = Instance.new("TextLabel", surfaceGui)
    textLabel.Size = UDim2.new(1, 0, 1, 0)
    textLabel.BackgroundTransparency = 1
    textLabel.Text = "All Hallow's AutoFarm"
    textLabel.TextColor3 = Color3.new(1, 1, 1)
    textLabel.TextScaled = true
    
    platform.Parent = workspace
    
    State.platformCreated = true
end

local function teleportToPlatform()
    if State.teleported then return end
    
    local char = player.Character
    if not char then return end
    
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    
    -- Create platform first
    if not State.platformCreated then
        createPlatform()
    end
    
    -- Teleport to platform
    State.teleported = true
    
    local tweenInfo = TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    local targetCFrame = CFrame.new(PLATFORM_POSITION + Vector3.new(0, PLATFORM_TELEPORT_HEIGHT, 0))
    local tween = TweenService:Create(hrp, tweenInfo, {CFrame = targetCFrame})
    tween:Play()
end

local function checkAndReturnToPlatform()
    local now = tick()
    if now - State.lastPlatformCheck < PLATFORM_CHECK_INTERVAL then
        return
    end
    
    State.lastPlatformCheck = now
    local playerPos = getCachedPlayerPosition()
    if not playerPos then return end
    
    -- Check if player is on platform
    local onPlatform = isPositionInPlatform(playerPos)
    
    -- Only teleport if player was on platform before and now isn't
    if not onPlatform and State.playerWasOnPlatformLastCheck and not State.forcedTeleportInProgress then
        print("Player moved off platform, teleporting back...")
        State.forcedTeleportInProgress = true
        
        local char = player.Character
        if not char then 
            State.forcedTeleportInProgress = false
            State.playerWasOnPlatformLastCheck = false
            return 
        end
        
        local hrp = char:FindFirstChild("HumanoidRootPart")
        if not hrp then 
            State.forcedTeleportInProgress = false
            State.playerWasOnPlatformLastCheck = false
            return 
        end
        
        -- Ensure platform exists
        if not State.platformCreated then
            createPlatform()
        end
        
        -- Teleport back to platform
        local tweenInfo = TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        local targetCFrame = CFrame.new(PLATFORM_POSITION + Vector3.new(0, PLATFORM_TELEPORT_HEIGHT, 0))
        local tween = TweenService:Create(hrp, tweenInfo, {CFrame = targetCFrame})
        tween:Play()
        
        State.forcedTeleportInProgress = false
        State.playerWasOnPlatformLastCheck = true
    else
        State.playerWasOnPlatformLastCheck = onPlatform
    end
end

local function isPlayerAlive()
    if not player.Character then return false end
    
    local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
    if not humanoid then return false end
    
    return humanoid.Health > 0
end

local function checkAutoTeleport()
    if State.autoTeleportTriggered then
        return false
    end
    
    if game.PlaceId == AUTOTELEPORT_PLACE_ID then
        State.autoTeleportTriggered = true
        return true
    end
    
    return false
end

local function getTargetPart(model)
    local enemyName = model.Name
    
    -- Default part search for all enemies
    local possibleParts = {
        "HumanoidRootPart",
        "Head",
        "Torso", 
        "UpperTorso",
        "LowerTorso",
        "Chest",
        "Body"
    }
    
    for _, partName in ipairs(possibleParts) do
        local part = model:FindFirstChild(partName)
        if part and part:IsA("BasePart") then
            return part
        end
    end
    
    for _, child in ipairs(model:GetChildren()) do
        if child:IsA("BasePart") then
            return child
        end
    end
    
    return nil
end

local function findEnemies()
    if not State.playerAlive or not State.shootingEnabled then 
        return {}
    end
    
    local now = tick()
    
    if now - cache.lastWorkspaceUpdate > cache.workspaceUpdateInterval then
        cache.workspaceChildren = workspace:GetChildren()
        cache.lastWorkspaceUpdate = now
    end
    
    local enemies = {}
    local priorityEnemies = {}
    
    for _, model in ipairs(cache.workspaceChildren) do
        if model:IsA("Model") and model.Parent == workspace then
            local enemyName = model.Name
            
            -- Skip ignored enemies
            if IGNORE_ENEMIES[enemyName] then
                continue
            end
            
            local humanoid = model:FindFirstChildOfClass("Humanoid")
            
            if humanoid and humanoid.Health > 0 then
                local isPlayerCharacter = false
                for _, plr in ipairs(Players:GetPlayers()) do
                    if plr.Character == model then
                        isPlayerCharacter = true
                        break
                    end
                end
                
                if not isPlayerCharacter then
                    local targetPart = getTargetPart(model)
                    if targetPart then
                        local enemyData = {
                            Model = model,
                            Humanoid = humanoid,
                            TargetPart = targetPart,
                            Position = targetPart.Position,
                            Name = enemyName,
                            Priority = PRIORITY_ENEMIES[enemyName] or 99,
                            LastSeen = now,
                            IsHellfireMeteor = enemyName == "Hellfire Meteor",
                            IsLordUmberhallow = enemyName == "Lord Umberhallow" or enemyName == "Lord Umberhallow, The Infernal Insurrectionist",
                            IsGrudgefulPuppet = enemyName == "Grudgeful Puppet"
                        }
                        
                        -- Track boss spawning (only count if alive)
                        if enemyData.IsLordUmberhallow then
                            State.bossHasSpawned = true
                        end
                        
                        -- Add to appropriate list based on priority
                        if enemyData.Priority < 99 then
                            table.insert(priorityEnemies, enemyData)
                        else
                            table.insert(enemies, enemyData)
                        end
                    end
                end
            end
        end
    end
    
    -- Sort priority enemies by priority (1 = highest)
    if #priorityEnemies > 0 then
        table.sort(priorityEnemies, function(a, b)
            if a.Priority ~= b.Priority then
                return a.Priority < b.Priority
            end
            -- If same priority, sort by distance
            local playerPos = getCachedPlayerPosition()
            if playerPos then
                local distA = (a.Position - playerPos).Magnitude
                local distB = (b.Position - playerPos).Magnitude
                return distA < distB
            end
            return a.Name < b.Name
        end)
        return priorityEnemies
    end
    
    return enemies
end

local function selectTarget()
    if not State.playerAlive or not State.shootingEnabled then 
        return nil
    end
    
    local enemies = findEnemies()
    
    if #enemies == 0 then
        return nil
    end
    
    if State.currentTarget then
        local targetModel = State.currentTarget.Model
        if targetModel and targetModel.Parent then
            local humanoid = targetModel:FindFirstChildOfClass("Humanoid")
            if humanoid and humanoid.Health > 0 then
                return State.currentTarget
            end
        end
    end
    
    local character = player.Character
    if not character then 
        return enemies[1] 
    end
    
    local humanoidRootPart = character:FindFirstChild("HumanoidRootPart")
    if not humanoidRootPart then 
        return enemies[1] 
    end
    
    local playerPos = humanoidRootPart.Position
    local closestEnemy = enemies[1]
    local closestDistance = math.huge
    
    for _, enemy in ipairs(enemies) do
        local distance = (enemy.Position - playerPos).Magnitude
        if distance < closestDistance then
            closestDistance = distance
            closestEnemy = enemy
        end
    end
    
    return closestEnemy
end

local function getValidTool()
    if not State.playerAlive or not State.shootingEnabled then 
        return nil 
    end
    
    local character = player.Character
    if not character then 
        return nil 
    end
    
    local tool = character:FindFirstChild(CONFIG.TOOL_NAME)
    if not tool then 
        return nil 
    end
    
    local remote = tool:FindFirstChild(CONFIG.REMOTE_NAME)
    local handle = tool:FindFirstChild("Handle")
    
    if remote and handle and remote:IsA("RemoteFunction") then
        return {Tool = tool, Remote = remote, Handle = handle}
    end
    
    return nil
end

local function equipTool()
    local now = tick()
    
    if not State.playerAlive then 
        task.wait(0.5)
        return equipTool()
    end
    
    if now - State.lastToolEquipTime < State.toolEquipCooldown then
        return false
    end
    
    local character = player.Character
    if not character then 
        task.wait(0.5)
        return equipTool()
    end
    
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if not humanoid then 
        task.wait(0.5)
        return equipTool()
    end
    
    local tool = character:FindFirstChild(CONFIG.TOOL_NAME)
    if tool then
        humanoid:EquipTool(tool)
        State.lastToolEquipTime = now
        return true
    end
    
    local backpack = player:FindFirstChild("Backpack")
    if backpack then
        tool = backpack:FindFirstChild(CONFIG.TOOL_NAME)
        if tool then
            tool.Parent = character
            task.wait(0.1)
            humanoid:EquipTool(tool)
            State.lastToolEquipTime = now
            return true
        end
    end
    
    return false
end

local function attemptFire()
    if not State.isRunning or State.specialMode or State.bossCompleted then 
        return 
    end
    if not State.playerAlive or not State.shootingEnabled then 
        return 
    end
    
    local success, targetResult = pcall(function()
        State.currentTarget = selectTarget()
        return State.currentTarget
    end)
    
    if not success then
        State.shootingErrors = State.shootingErrors + 1
        if State.shootingErrors > State.maxShootingErrors then
            State.shootingEnabled = false
            task.wait(5)
            State.shootingEnabled = true
            State.shootingErrors = 0
        end
        return
    end
    
    if not targetResult then
        return
    end
    
    local toolData
    local toolSuccess, toolResult = pcall(function()
        toolData = getValidTool()
        return toolData
    end)
    
    if not toolSuccess then
        State.shootingErrors = State.shootingErrors + 1
        return
    end
    
    if not toolResult then 
        local equipSuccess, equipResult = pcall(function()
            return equipTool()
        end)
        
        if not equipSuccess then
            State.shootingErrors = State.shootingErrors + 1
            return
        end
        
        if not equipResult then 
            return 
        end
        
        local toolRetrySuccess, toolRetryResult = pcall(function()
            toolData = getValidTool()
            return toolData
        end)
        
        if not toolRetrySuccess or not toolRetryResult then 
            return 
        end
        
        toolData = toolRetryResult
    end
    
    local now = tick()
    if now - State.lastFireTime < CONFIG.FIRE_RATE then 
        return 
    end
    
    State.lastFireTime = now
    
    local targetPart = targetResult.TargetPart
    if not targetPart then
        return
    end
    
    local targetPos = targetPart.Position
    
    -- Add random offset for priority enemies to ensure hits register
    if targetResult.Priority < 99 then
        -- Add random offset (3-4 studs) in all directions
        local randomOffset = Vector3.new(
            math.random(3, 4) * (math.random() > 0.5 and 1 or -1),
            math.random(3, 4) * (math.random() > 0.5 and 1 or -1),
            math.random(3, 4) * (math.random() > 0.5 and 1 or -1)
        )
        targetPos = targetPos + randomOffset
    end
    
    local camera = workspace.CurrentCamera
    if not camera then 
        return 
    end
    
    local cameraPosition = camera.CFrame.Position
    local direction = (targetPos - cameraPosition).Unit
    
    local startPos = targetPos - (direction * 5)
    local endPos = targetPos
    
    local fireSuccess = pcall(function()
        toolData.Remote:InvokeServer("fire", {startPos, endPos, State.chargeValue})
    end)
    
    if not fireSuccess then
        State.shootingErrors = State.shootingErrors + 1
        
        if State.shootingErrors > State.maxShootingErrors then
            State.shootingEnabled = false
            task.wait(3)
            State.shootingEnabled = true
            State.shootingErrors = 0
        end
    else
        State.shootingErrors = 0
    end
end

local function equipSuspiciousInvitation()
    local character = player.Character
    if not character then return false end
    
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if not humanoid then return false end
    
    -- First unequip Equinox Cannon if equipped
    local cannon = character:FindFirstChild(CONFIG.TOOL_NAME)
    if cannon then
        cannon.Parent = player.Backpack
    end
    
    task.wait(0.5)
    
    -- Check if Suspicious Invitation is in character
    local invitation = character:FindFirstChild("Suspicious Invitation")
    if not invitation then
        -- Check backpack
        local backpack = player:FindFirstChild("Backpack")
        if backpack then
            invitation = backpack:FindFirstChild("Suspicious Invitation")
            if invitation then
                invitation.Parent = character
                task.wait(0.2)
            end
        end
    end
    
    if invitation then
        humanoid:EquipTool(invitation)
        task.wait(0.5)
        return true
    end
    
    return false
end

local function checkBossStatus()
    -- Check both boss phases
    local lordUmberhallowPhase1 = workspace:FindFirstChild("Lord Umberhallow")
    local lordUmberhallowPhase2 = workspace:FindFirstChild("Lord Umberhallow, The Infernal Insurrectionist")
    
    -- Track phase transitions
    if lordUmberhallowPhase2 then
        -- Second phase exists - boss is in final phase
        local humanoid = lordUmberhallowPhase2:FindFirstChildOfClass("Humanoid")
        if humanoid then
            if humanoid.Health <= 0 then
                -- Final phase is dead
                if not State.bossFinalPhaseDefeated then
                    State.bossFinalPhaseDefeated = true
                    State.bossDefeatedTime = tick()
                    print("Final boss phase defeated!")
                end
                return "final_phase_dead"
            else
                -- Final phase is still alive
                return "final_phase_alive"
            end
        end
    elseif lordUmberhallowPhase1 then
        -- First phase exists
        local humanoid = lordUmberhallowPhase1:FindFirstChildOfClass("Humanoid")
        if humanoid then
            if humanoid.Health <= 0 then
                -- First phase is dead
                if not State.bossPhaseOneDefeated then
                    State.bossPhaseOneDefeated = true
                    print("First boss phase defeated, waiting for second phase...")
                end
                return "first_phase_dead"
            else
                -- First phase is alive
                return "first_phase_alive"
            end
        end
    else
        -- No boss found in workspace
        if State.bossPhaseOneDefeated or State.bossFinalPhaseDefeated then
            return "completely_gone"
        end
        return "not_spawned"
    end
    
    return "unknown"
end

local function checkIfBossCompletelyGone()
    -- Only trigger teleport if the final phase was completely removed from workspace
    local bossStatus = checkBossStatus()
    
    if bossStatus == "completely_gone" and State.bossFinalPhaseDefeated then
        -- Final phase was defeated and completely removed from workspace
        return true
    end
    
    return false
end

local function createPartyAndJoin()
    -- First create the party
    local createSuccess = pcall(function()
        local args = {
            [1] = "createParty",
            [2] = {
                ["settings"] = {
                    ["Visual"] = true,
                    ["FriendsOnly"] = true,
                    ["TormentMode"] = true
                },
                ["subplace"] = "AllHallows"
            }
        }
        
        local partyRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("PartySystem"):WaitForChild("PartyFunction")
        partyRemote:InvokeServer(unpack(args))
        return true
    end)
    
    if not createSuccess then
        return false
    end
    
    task.wait(2)
    
    -- Then join the subplace
    local joinSuccess = pcall(function()
        local args = {
            [1] = "joinSubplace",
            [2] = {}
        }
        
        local partyRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("PartySystem"):WaitForChild("PartyFunction")
        partyRemote:InvokeServer(unpack(args))
        return true
    end)
    
    return joinSuccess
end

local function attemptHallowsTeleport()
    State.bossCompleted = true
    State.specialMode = true
    State.isRunning = false
    State.shootingEnabled = false
    
    -- Unequip cannon first
    local character = player.Character
    if character then
        local cannon = character:FindFirstChild(CONFIG.TOOL_NAME)
        if cannon then
            cannon.Parent = player.Backpack
        end
    end
    
    task.wait(1)
    
    -- Equip Suspicious Invitation
    local equipped = equipSuspiciousInvitation()
    if not equipped then
        -- If Suspicious Invitation not found, try to teleport anyway
        print("Suspicious Invitation not found, attempting teleport anyway...")
    end
    
    task.wait(2)
    
    -- Try to teleport to dungeon
    local success = false
    for attempt = 1, State.maxDungeonAttempts do
        State.dungeonTeleportAttempts = attempt
        
        success = createPartyAndJoin()
        
        if success then
            break
        end
        
        if attempt < State.maxDungeonAttempts then
            task.wait(3)
        end
    end
    
    return success
end

local function handleDungeonTeleport()
    local success = attemptHallowsTeleport()
    
    if not success then
        State.bossCompleted = false
        State.specialMode = false
        State.isRunning = true
        State.shootingEnabled = true
        State.waitingForTeleport = false
        State.teleportTimerStarted = false
    end
end

local function farmingLoop()
    local lastBossCheck = 0
    local bossCheckInterval = 2
    local lastTeleportCheck = 0
    local teleportCheckInterval = 1
    local lastPlatformCheck = 0
    local platformCheckInterval = 5  -- Check less frequently
    
    while State.isRunning and not State.bossCompleted do
        local now = tick()
        
        State.playerAlive = isPlayerAlive()
        
        if State.playerAlive then
            if checkAutoTeleport() then
                State.bossCompleted = true
                State.specialMode = true
                State.isRunning = false
                State.shootingEnabled = false
                task.wait(2)
                
                -- Equip Suspicious Invitation first
                local equipped = equipSuspiciousInvitation()
                if not equipped then
                    State.bossCompleted = false
                    State.specialMode = false
                    State.isRunning = true
                    State.shootingEnabled = true
                    State.autoTeleportTriggered = false
                    continue
                end
                
                task.wait(1)
                
                -- Create party and join directly
                local success = createPartyAndJoin()
                
                if not success then
                    State.bossCompleted = false
                    State.specialMode = false
                    State.isRunning = true
                    State.shootingEnabled = true
                    State.autoTeleportTriggered = false
                end
                break
            end
            
            -- Check if player is on platform, if not teleport back (less frequent check)
            if now - lastPlatformCheck > platformCheckInterval then
                checkAndReturnToPlatform()
                lastPlatformCheck = now
            end
            
            if now - lastBossCheck > bossCheckInterval then
                local bossGone = checkIfBossCompletelyGone()
                
                if bossGone and State.bossHasSpawned and not State.bossCompleted and not State.teleportTimerStarted then
                    -- Boss final phase is completely gone from workspace, start 5-second timer for teleport
                    State.bossHasSpawned = false
                    State.waitingForTeleport = true
                    State.teleportTimerStarted = true
                    print("Lord Umberhallow, The Infernal Insurrectionist completely defeated. Starting 5-second timer for dungeon teleport...")
                end
                
                lastBossCheck = now
            end
            
            if State.waitingForTeleport then
                -- Check if 5 seconds have passed since boss was completely gone
                if now - lastTeleportCheck > teleportCheckInterval then
                    local timeSinceBossDefeated = now - State.bossDefeatedTime
                    
                    if timeSinceBossDefeated >= 5 then
                        -- 5 seconds have passed, trigger dungeon teleport
                        State.waitingForTeleport = false
                        handleDungeonTeleport()
                        break
                    else
                        -- Still waiting, show countdown
                        local timeLeft = 5 - math.floor(timeSinceBossDefeated)
                        if timeLeft <= 3 then
                            print("Teleporting to dungeon in " .. timeLeft .. " seconds...")
                        end
                    end
                    
                    lastTeleportCheck = now
                end
            else
                -- Normal farming - continue shooting all enemies (except ignored ones)
                attemptFire()
            end
        else
            State.currentTarget = nil
        end
        
        RunService.Heartbeat:Wait()
    end
end

local function onCharacterAdded(character)
    task.wait(2)
    
    if game.PlaceId == SPECIFIC_PLACE_ID then
        -- Send skip command
        if not State.skipAllSaid then
            sendSkipCommands()
        end
        
        -- Teleport to platform after skip command
        task.wait(1)
        if not State.teleported then
            teleportToPlatform()
        end
    end
    
    if State.isRunning and not State.specialMode and not State.bossCompleted then
        if isPlayerAlive() then
            equipTool()
        end
    end
    
    State.shootingEnabled = true
    State.shootingErrors = 0
    State.playerWasOnPlatformLastCheck = true  -- Reset when character spawns
end

local function initialize()
    if not player.Character then
        player.CharacterAdded:Wait()
    end
    
    player.CharacterAdded:Connect(onCharacterAdded)
    
    onCharacterAdded(player.Character)
    
    task.spawn(farmingLoop)
    
    task.spawn(function()
        while State.isRunning and not State.bossCompleted do
            task.wait(30)
            cache.workspaceChildren = {}
        end
    end)
end

task.spawn(function()
    while not game:IsLoaded() do
        task.wait(0.5)
    end
    
    while not Players.LocalPlayer do
        task.wait(0.5)
    end
    
    player = Players.LocalPlayer
    
    if not player.Character then
        player.CharacterAdded:Wait()
    end
    
    task.wait(2)
    
    local success, err = pcall(initialize)
    if not success then
        task.wait(5)
        pcall(initialize)
    end
end)

return {
    Stop = function()
        State.isRunning = false
        State.shootingEnabled = false
    end,
    
    Start = function()
        if not State.isRunning then
            State.isRunning = true
            State.shootingEnabled = true
            task.spawn(farmingLoop)
        end
    end,
    
    EnableShooting = function()
        State.shootingEnabled = true
        State.shootingErrors = 0
    end,
    
    DisableShooting = function()
        State.shootingEnabled = false
    end,
    
    EquipTool = equipTool,
    
    ForceReturnToPlatform = function()
        checkAndReturnToPlatform()
    end,
    
    AddIgnoreEnemy = function(enemyName)
        IGNORE_ENEMIES[enemyName] = true
    end,
    
    RemoveIgnoreEnemy = function(enemyName)
        IGNORE_ENEMIES[enemyName] = nil
    end,
    
    GetStatus = function()
        local playerPos = getCachedPlayerPosition()
        local onPlatform = isPositionInPlatform(playerPos)
        local bossStatus = checkBossStatus()
        
        return {
            BossSpawned = State.bossHasSpawned,
            BossCompleted = State.bossCompleted,
            BossStatus = bossStatus,
            BossPhaseOneDefeated = State.bossPhaseOneDefeated,
            BossFinalPhaseDefeated = State.bossFinalPhaseDefeated,
            CurrentTarget = State.currentTarget and State.currentTarget.Name or "None",
            AutoTeleportTriggered = State.autoTeleportTriggered,
            CurrentPlaceId = game.PlaceId,
            PlayerAlive = State.playerAlive,
            ShootingEnabled = State.shootingEnabled,
            ShootingErrors = State.shootingErrors,
            PlatformCreated = State.platformCreated,
            Teleported = State.teleported,
            OnPlatform = onPlatform,
            PlayerPosition = playerPos,
            DungeonAttempts = State.dungeonTeleportAttempts,
            WaitingForTeleport = State.waitingForTeleport,
            TimeSinceBossDefeated = State.bossDefeatedTime > 0 and (tick() - State.bossDefeatedTime) or 0,
            TimeLeftUntilTeleport = State.bossDefeatedTime > 0 and math.max(0, 5 - (tick() - State.bossDefeatedTime)) or 0,
            ForcedTeleportInProgress = State.forcedTeleportInProgress,
            IgnoredEnemies = IGNORE_ENEMIES
        }
    end,
    
    TriggerDungeon = function()
        if not State.bossCompleted then
            handleDungeonTeleport()
        end
    end,
    
    ResetShooting = function()
        State.shootingEnabled = true
        State.shootingErrors = 0
        State.lastFireTime = 0
        equipTool()
    end
}
