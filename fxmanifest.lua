fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'aimeri_drugRuns'
author 'Aimeri'
description 'Server-authoritative drug delivery runs using aimeri_bridge.'
version '2.0.0'
shared_scripts { '@aimeri_bridge/import.lua', 'config.lua' }
client_scripts { 'client.lua' }
server_scripts { 'server.lua' }
dependency 'aimeri_bridge'
