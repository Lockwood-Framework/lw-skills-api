fx_version 'cerulean'
game 'rdr3'
rdr3_warning 'I acknowledge that this is a prerelease build of RedM, and I am aware my resources *will* become incompatible once RedM ships.'

name 'lw-skills-api'
description 'Lockwood Framework — Skill definition registry, XP progression, level tracking, unlock resolution, and global boost management.'
version     '1.0.0'
author 'Morgrhim'

dependencies {
    'lw-db',
    'lw-shared',
    'lw-characters-api',
}

server_scripts {
    'server/config.lua',
    'server/definitions.lua',
    'server/curves.lua',
    'server/session.lua',
    'server/boosts.lua',
    'server/skills.lua',
    'server/main.lua',
}