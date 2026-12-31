local dealerPed, deliveryPed, spawnedVehicle, carryObject
local activeRun, isCarryingBox, busy = nil, false, false
local function notify(message, kind) AimeriBridge.Notify(message, kind or 'inform') end
local function loadModel(model)
    local hash = type(model) == 'number' and model or joaat(model)
    if not IsModelInCdimage(hash) or not IsModelValid(hash) then return nil end
    RequestModel(hash); local deadline = GetGameTimer() + 10000
    while not HasModelLoaded(hash) and GetGameTimer() < deadline do Wait(50) end
    if not HasModelLoaded(hash) then return nil end
    return hash
end
local function loadAnim(dict)
    RequestAnimDict(dict); local deadline = GetGameTimer() + 10000
    while not HasAnimDictLoaded(dict) and GetGameTimer() < deadline do Wait(50) end
    return HasAnimDictLoaded(dict)
end
local function stopCarry()
    if carryObject and DoesEntityExist(carryObject) then DeleteEntity(carryObject) end
    carryObject = nil; isCarryingBox = false; ClearPedSecondaryTask(PlayerPedId())
end
local function startCarry()
    if isCarryingBox then return end
    local ped = PlayerPedId(); local model = loadModel(Config.PackageProp)
    if not model or not loadAnim(Config.CarryAnimDict) then return end
    carryObject = CreateObject(model, 0.0, 0.0, 0.0, false, false, false)
    AttachEntityToEntity(carryObject, ped, GetPedBoneIndex(ped, 28422), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, true, true, false, true, 1, true)
    TaskPlayAnim(ped, Config.CarryAnimDict, Config.CarryAnim, 5.0, -1.0, -1, 50, 0.0, false, false, false)
    SetModelAsNoLongerNeeded(model); isCarryingBox = true
end
local function cleanupDeliveryPed()
    if deliveryPed and DoesEntityExist(deliveryPed) then
        if GetResourceState('ox_target') == 'started' then exports.ox_target:removeLocalEntity(deliveryPed) end
        DeleteEntity(deliveryPed)
    end
    deliveryPed = nil
end
local function cleanupVehicle()
    if spawnedVehicle and DoesEntityExist(spawnedVehicle) then DeleteVehicle(spawnedVehicle) end
    spawnedVehicle = nil
end
local function setWaypoint(index)
    local spot = activeRun and index and activeRun.route[index]
    if spot then SetNewWaypoint(spot.x, spot.y) else SetNewWaypoint(Config.PedLocation.x, Config.PedLocation.y) end
end
local function spawnDeliveryPed(index)
    cleanupDeliveryPed(); local spot = activeRun.route[index]
    if not spot then return end
    local model = loadModel(Config.DeliveryPedModel)
    if not model then notify('Could not load the delivery contact.', 'error'); return end
    deliveryPed = CreatePed(4, model, spot.x + 3.0, spot.y, spot.z - 1.0, 0.0, false, false)
    SetEntityAsMissionEntity(deliveryPed, true, true); SetEntityInvincible(deliveryPed, true)
    SetBlockingOfNonTemporaryEvents(deliveryPed, true); FreezeEntityPosition(deliveryPed, true)
    TaskStartScenarioInPlace(deliveryPed, 'WORLD_HUMAN_STAND_MOBILE', 0, true)
    AimeriBridge.AddEntityTarget(deliveryPed, {{ name = 'aimeri_drugRuns_deliver', label = 'Deliver Package', icon = 'fa-solid fa-box', onSelect = function() TriggerEvent('aimeri_drugRuns:client:deliver', index) end }}, 2.5)
    SetModelAsNoLongerNeeded(model); setWaypoint(index)
end
local function spawnRunVehicle(plate)
    local model = loadModel(Config.VehicleModel); if not model then return false end
    local c = Config.VehicleSpawnLocation
    local vehicle = CreateVehicle(model, c.x, c.y, c.z, c.w, true, false)
    if not DoesEntityExist(vehicle) then SetModelAsNoLongerNeeded(model); return false end
    SetEntityAsMissionEntity(vehicle, true, true); SetVehicleOnGroundProperly(vehicle)
    SetVehicleNumberPlateText(vehicle, plate); SetVehicleDoorsLocked(vehicle, 1); SetVehRadioStation(vehicle, 'OFF')
    spawnedVehicle = vehicle; TriggerEvent('vehiclekeys:client:SetOwner', plate)
    SetModelAsNoLongerNeeded(model); return true
end
local function startRun()
    if busy or activeRun then return end
    busy = true; local result = AimeriBridge.TriggerServerCallback('aimeri_drugRuns:server:start')
    if not result or not result.ok then notify(result and result.message or 'The dealer is unavailable.', 'error'); busy = false; return end
    activeRun = { id = result.runId, route = result.route, nextIndex = 1, remaining = result.count, completed = false }
    if not spawnRunVehicle(result.plate) then
        TriggerServerEvent('aimeri_drugRuns:server:cancel', activeRun.id); activeRun = nil
        notify('The van could not be spawned. The run was cancelled; the entry fee is not refundable.', 'error')
        busy = false; return
    end
    startCarry(); notify('The run has started. Deliver all packages, then return the van to the dealer.', 'success')
    spawnDeliveryPed(1); busy = false
end
RegisterNetEvent('aimeri_drugRuns:client:deliver', function(index)
    if busy or not activeRun or activeRun.completed or index ~= activeRun.nextIndex then return end
    busy = true
    local ok = AimeriBridge.Progress({ name = 'aimeri_drugRuns_delivery', label = 'Handing over package...', duration = 2500, canCancel = true, disable = { move = true, car = true, combat = true } })
    if not ok then busy = false; return end
    local result = AimeriBridge.TriggerServerCallback('aimeri_drugRuns:server:deliver', activeRun.id, index)
    if not result or not result.ok then notify(result and result.message or 'Delivery failed.', 'error'); busy = false; return end
    activeRun.nextIndex = result.nextIndex; activeRun.remaining = result.remaining
    notify(('Package delivered. You received %d %s.'):format(result.reward, Config.RewardItem), 'success')
    cleanupDeliveryPed(); stopCarry()
    if result.completed then
        activeRun.completed = true; setWaypoint(nil)
        notify('All deliveries complete. Return the van to the dealer for your entry-fee refund.', 'success')
    else startCarry(); spawnDeliveryPed(activeRun.nextIndex) end
    busy = false
end)
local function returnRun()
    if busy or not activeRun then return end
    busy = true; local result = AimeriBridge.TriggerServerCallback('aimeri_drugRuns:server:finish', activeRun.id)
    if not result or not result.ok then notify(result and result.message or 'The run could not be completed.', 'error'); busy = false; return end
    cleanupDeliveryPed(); stopCarry(); cleanupVehicle(); activeRun = nil
    notify(('Run completed. Your $%d entry fee was refunded.'):format(result.refund), 'success'); busy = false
end
local function cancelRun()
    if busy or not activeRun then return end
    TriggerServerEvent('aimeri_drugRuns:server:cancel', activeRun.id)
    cleanupDeliveryPed(); stopCarry(); cleanupVehicle(); activeRun = nil
end
local function spawnDealer()
    local model = loadModel(Config.PedModel)
    if not model then print('[aimeri_drugRuns] Failed to load dealer ped model.'); return end
    local c = Config.PedLocation
    dealerPed = CreatePed(0, model, c.x, c.y, c.z - 1.0, c.w, false, false)
    SetEntityAsMissionEntity(dealerPed, true, true); SetEntityInvincible(dealerPed, true)
    SetBlockingOfNonTemporaryEvents(dealerPed, true); FreezeEntityPosition(dealerPed, true)
    AimeriBridge.AddEntityTarget(dealerPed, {
        { name = 'aimeri_drugRuns_start', label = Config.TargetLabel, icon = 'fa-solid fa-comment', canInteract = function() return activeRun == nil end, onSelect = startRun },
        { name = 'aimeri_drugRuns_return', label = 'Return Completed Run', icon = 'fa-solid fa-van-shuttle', canInteract = function() return activeRun ~= nil and activeRun.completed end, onSelect = returnRun },
        { name = 'aimeri_drugRuns_cancel', label = 'Cancel Active Run', icon = 'fa-solid fa-xmark', canInteract = function() return activeRun ~= nil and not activeRun.completed end, onSelect = cancelRun }
    }, 2.5)
    SetModelAsNoLongerNeeded(model)
end
CreateThread(spawnDealer)
AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    cleanupDeliveryPed(); stopCarry(); cleanupVehicle()
    if dealerPed and DoesEntityExist(dealerPed) then
        if GetResourceState('ox_target') == 'started' then exports.ox_target:removeLocalEntity(dealerPed) end
        DeleteEntity(dealerPed)
    end
end)
