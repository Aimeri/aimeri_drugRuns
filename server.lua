local Runs, Cooldowns = {}, {}
local RESOURCE = GetCurrentResourceName()

local function notify(src, message, kind)
    AimeriBridge.Notify(src, message, kind or 'inform')
end

local function near(src, coords, distance)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    return #(GetEntityCoords(ped) - coords) <= distance
end

local function removeTaggedPackages(src, run)
    if run and run.remaining > 0 then
        AimeriBridge.RemoveItem(src, Config.Package.item, run.remaining, run.metadata)
    end
end

local function makeRoute()
    local pool = {}
    for i = 1, #Config.DropSpots do pool[i] = Config.DropSpots[i] end
    for i = #pool, 2, -1 do
        local j = math.random(i)
        pool[i], pool[j] = pool[j], pool[i]
    end
    local route = {}
    for i = 1, Config.DeliveriesPerRun do
        local p = pool[i]
        route[i] = { x = p.x, y = p.y, z = p.z }
    end
    return route
end

AimeriBridge.RegisterCallback('aimeri_drugRuns:server:start', function(src, cb)
    if Runs[src] then return cb({ ok = false, message = 'You already have an active run.' }) end
    if #Config.DropSpots < Config.DeliveriesPerRun then
        print(('[%s] Not enough configured drop spots for DeliveriesPerRun.'):format(RESOURCE))
        return cb({ ok = false, message = 'The dealer cannot arrange a run right now.' })
    end
    if not near(src, Config.PedLocation, Config.DealerDistance) then
        return cb({ ok = false, message = 'You are too far away from the dealer.' })
    end

    local job = AimeriBridge.GetJob(src)
    local jobName = type(job) == 'table' and job.name or job
    if jobName and Config.PoliceJobs[jobName] then
        return cb({ ok = false, message = 'This person has nothing to say to you.' })
    end

    local citizenid = AimeriBridge.GetIdentifier(src)
    if not citizenid then return cb({ ok = false, message = 'Your character is not ready.' }) end
    local now = os.time()
    if Cooldowns[citizenid] and now < Cooldowns[citizenid] then
        return cb({ ok = false, message = ('The dealer needs %d more seconds.'):format(Cooldowns[citizenid] - now) })
    end
    if AimeriBridge.GetMoney(src, Config.MoneyAccount) < Config.StartMoney then
        return cb({ ok = false, message = ('You need $%d to start.'):format(Config.StartMoney) })
    end
    if not AimeriBridge.HasItem(src, Config.StartItem, 1) then
        return cb({ ok = false, message = ('You need a %s to start.'):format(Config.StartItem) })
    end

    local runId = ('%s:%s:%s'):format(src, now, math.random(100000, 999999))
    local metadata = { aimeriDrugRun = runId }
    local count = Config.DeliveriesPerRun
    if not AimeriBridge.CanCarryItem(src, Config.Package.item, count, metadata) then
        return cb({ ok = false, message = 'You do not have enough inventory space for the packages.' })
    end
    if not AimeriBridge.RemoveMoney(src, Config.MoneyAccount, Config.StartMoney, 'aimeri_drugRuns:start') then
        return cb({ ok = false, message = 'Payment failed.' })
    end
    if not AimeriBridge.RemoveItem(src, Config.StartItem, 1) then
        AimeriBridge.AddMoney(src, Config.MoneyAccount, Config.StartMoney, 'aimeri_drugRuns:payment_rollback')
        return cb({ ok = false, message = 'Your start item could not be collected.' })
    end
    if not AimeriBridge.AddItem(src, Config.Package.item, count, metadata) then
        AimeriBridge.AddItem(src, Config.StartItem, 1)
        AimeriBridge.AddMoney(src, Config.MoneyAccount, Config.StartMoney, 'aimeri_drugRuns:inventory_rollback')
        return cb({ ok = false, message = 'The packages could not be issued; payment was returned.' })
    end

    local route = makeRoute()
    local plate = ('RUN%05d'):format(math.random(0, 99999))
    Runs[src] = {
        id = runId, citizenid = citizenid, metadata = metadata, route = route,
        nextIndex = 1, remaining = count, plate = plate, completed = false, paid = true
    }
    Cooldowns[citizenid] = now + Config.GlobalCooldown
    return cb({ ok = true, runId = runId, route = route, plate = plate, count = count })
end)

AimeriBridge.RegisterCallback('aimeri_drugRuns:server:deliver', function(src, cb, runId, index)
    local run = Runs[src]
    if not run or run.id ~= runId or run.citizenid ~= AimeriBridge.GetIdentifier(src) then
        return cb({ ok = false, message = 'Your delivery run is no longer active.' })
    end
    if run.completed or index ~= run.nextIndex then
        return cb({ ok = false, message = 'That delivery is not currently available.' })
    end
    local spot = run.route[run.nextIndex]
    if not spot or not near(src, vector3(spot.x, spot.y, spot.z), Config.DeliveryDistance) then
        return cb({ ok = false, message = 'You are not at the assigned drop location.' })
    end
    if not AimeriBridge.HasItem(src, Config.Package.item, 1, run.metadata) then
        return cb({ ok = false, message = 'You do not have the assigned package.' })
    end

    local rewardAmount = math.random(Config.RewardAmount.min, Config.RewardAmount.max)
    if not AimeriBridge.CanCarryItem(src, Config.RewardItem, rewardAmount) then
        return cb({ ok = false, message = 'Make room in your inventory before delivering.' })
    end
    if not AimeriBridge.RemoveItem(src, Config.Package.item, 1, run.metadata) then
        return cb({ ok = false, message = 'The package could not be removed.' })
    end
    if not AimeriBridge.AddItem(src, Config.RewardItem, rewardAmount) then
        AimeriBridge.AddItem(src, Config.Package.item, 1, run.metadata)
        return cb({ ok = false, message = 'The reward could not be added; try again.' })
    end

    run.remaining = run.remaining - 1
    run.nextIndex = run.nextIndex + 1
    if run.remaining <= 0 then run.completed = true end
    return cb({ ok = true, completed = run.completed, nextIndex = run.nextIndex, remaining = run.remaining, reward = rewardAmount })
end)

AimeriBridge.RegisterCallback('aimeri_drugRuns:server:finish', function(src, cb, runId)
    local run = Runs[src]
    if not run or run.id ~= runId or run.citizenid ~= AimeriBridge.GetIdentifier(src) then
        return cb({ ok = false, message = 'You do not have an active run to return.' })
    end
    if not run.completed then return cb({ ok = false, message = 'Complete every delivery before returning the van.' }) end
    if not near(src, Config.PedLocation, Config.DealerDistance) then
        return cb({ ok = false, message = 'Return to the dealer first.' })
    end
    if run.paid then
        if not AimeriBridge.AddMoney(src, Config.MoneyAccount, Config.StartMoney, 'aimeri_drugRuns:completed_refund') then
            return cb({ ok = false, message = 'The refund failed. Please try again.' })
        end
        run.paid = false
    end
    Runs[src] = nil
    return cb({ ok = true, refund = Config.StartMoney })
end)

RegisterNetEvent('aimeri_drugRuns:server:cancel', function(runId)
    local src = source
    local run = Runs[src]
    if not run or run.id ~= runId then return end
    removeTaggedPackages(src, run)
    Runs[src] = nil
    notify(src, 'Run cancelled. The entry fee is not refundable.', 'error')
end)

AddEventHandler('playerDropped', function()
    local src = source
    local run = Runs[src]
    if run then removeTaggedPackages(src, run) end
    Runs[src] = nil
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= RESOURCE then return end
    for src, run in pairs(Runs) do removeTaggedPackages(src, run) end
end)
