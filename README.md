# aimeri_drugRuns v2.0.0

Server-authoritative drug delivery activity using `aimeri_bridge` for framework, inventory, target, notifications, progress and callbacks.

## Requirements and start order

Requires `ox_lib`, your configured framework/inventory/target providers, `aimeri_bridge` 1.0.1+, then this resource. Example QBOX order:

```cfg
ensure ox_lib
ensure qbx_core
ensure ox_inventory
ensure ox_target
ensure aimeri_bridge
ensure aimeri_drugRuns
```

For QBCore, start `qb-core` and the configured supported providers before `aimeri_bridge`.

## Inventory items

Add `strange_token` (run entry item), `suspicious_package` (delivery package), and `oxy` (reward) to your inventory's shared item definitions. Packages are added to player inventory with unique per-run metadata and removed only when delivered or the run is cancelled. This version does not create a trunk inventory; this avoids depending on provider-specific trunk APIs and makes package ownership verifiable through the bridge.

## Security and gameplay

The server validates dealer/drop proximity, job restrictions, per-character cooldown, payment, start item, package ownership and delivery order. Route, run ID, package metadata, reward amount and refund are server-controlled. The entry fee is refunded only after all deliveries are complete and the player returns to the dealer. Cancelling or disconnecting removes remaining run-tagged packages without refund.

Edit `config.lua` for locations, models, payment, item names, delivery count, reward range, distance limits and police job names. `GlobalCooldown` is seconds between starts per character. Vehicle keys use `vehiclekeys:client:SetOwner`; change that integration point if your key resource uses a different event.
