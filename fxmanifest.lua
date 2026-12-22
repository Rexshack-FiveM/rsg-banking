fx_version 'cerulean'
game 'gta5'
name 'rsg-banking'
author 'RexShack'
version '2.0.1'
repository 'https://github.com/Rexshack-FiveM/rsg-banking'
description 'RSG banking for FiveM for GTA V Enhanced: accounts, cards, cash machines, transfers, savings, loans, company and player owned banks'
shared_scripts { '@rsg-core/shared/locale.lua', '@rsg-core/shared/callback.lua', 'shared/config.lua' }
client_script 'client/main.lua'
server_scripts { '@oxmysql/lib/MySQL.lua', '@rsg-core/shared/economy.lua', 'server/main.lua', 'server/cards.lua', 'server/loans.lua', 'server/company.lua', 'server/owned.lua', 'server/creator.lua' }
ui_page 'html/index.html'
files { 'html/*', 'locales/*.json' }
dependencies { 'rsg-core', 'oxmysql' }
