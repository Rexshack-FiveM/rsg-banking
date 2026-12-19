fx_version 'cerulean'
game 'gta5'
name 'rsg-banking'
author 'RexShack'
version '1.2.0'
repository 'https://github.com/Rexshack-FiveM/rsg-banking'
description 'RSG banking for FiveM for GTA V Enhanced: visit a bank to deposit and withdraw cash'
shared_scripts { '@rsg-core/shared/locale.lua', '@rsg-core/shared/callback.lua', 'shared/config.lua' }
client_script 'client/main.lua'
server_scripts { '@oxmysql/lib/MySQL.lua', '@rsg-core/shared/economy.lua', 'server/main.lua' }
ui_page 'html/index.html'
files { 'html/*', 'locales/*.json' }
dependencies { 'rsg-core', 'oxmysql' }
