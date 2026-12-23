fx_version 'cerulean'
game 'gta5'
name 'rsg-garbage'
author 'RexShack'
version '1.1.1'
repository 'https://github.com/Rexshack-FiveM/rsg-garbage'
description 'RSG garbage collection job for FiveM for GTA V Enhanced: crews of up to four, routes that unlock by level, dirty bins, sorting, finds, achievements and leaderboards'
shared_scripts { '@rsg-core/shared/locale.lua', '@rsg-core/shared/callback.lua', 'shared/config.lua', 'shared/locations.lua' }
client_scripts { 'client/round.lua', 'client/main.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', '@rsg-core/shared/economy.lua', '@rsg-core/shared/employment.lua', 'server/settings.lua', 'server/players.lua', 'server/main.lua' }
ui_page 'html/index.html'
files { 'html/*', 'locales/*.json' }
dependencies { 'rsg-core', 'oxmysql' }
