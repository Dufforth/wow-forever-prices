-- The class tab's macro views: one-button macro, options and fight log for warrior, druid, hunter, paladin, shaman.

local K = DufforthTweaksHelperMenuKit
local L = K.L
local Header, Check, Button = K.Header, K.Check, K.Button
local refreshers = K.refreshers

local function BuildWarrior(page)
    local warrior = DufforthTweaksHelperWarrior
    local y = -4
    y = Header(page, y, L["One button for your warrior"])
    local function Text(height, font)
        local text = page:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        text:SetPoint("TOPLEFT", 12, y); text:SetWidth(K.PAGE_WIDTH - 34); text:SetJustifyH("LEFT")
        y = y - height
        return text
    end
    if not warrior or not warrior.state then
        Text(60):SetText(L["|cffff5555The warrior part of the addon didn't load.|r Exit the game completely and start it again: a /reload doesn't load files that are new to an addon."])
        return
    end
    Text(70):SetText(L["|cffffd100How to use it:|r two buttons that never mix. |cffffd100DTH Warrior|r hits one enemy; |cffffd100DTH Warrior AoE|r hits every enemy around you (Thunder Clap, Whirlwind, Cleave, Demoralizing Shout, Sweeping Strikes). Put each on your action bar and press the AoE one when 2 or more enemies are on you; the icon tells you. After every fight the addon rewrites both for the spells you know, your stances and your Battle Shout."])
    local status = Text(28)
    refreshers[#refreshers + 1] = function() status:SetText(warrior.state.status or "") end
    local preview = Text(250, "GameFontDisableSmall")
    refreshers[#refreshers + 1] = function()
        if not warrior.state.lines and not (InCombatLockdown and InCombatLockdown()) then warrior.SafeUpdate() end
        local lines = warrior.state.lines
        preview:SetText(lines and (L["The macro. The game tries one global-cooldown spell per press, so each stance has one line that steps through its spells. Victory Rush, Execute and Shield Bash go on their own keys; the icon flashes red when to press them:\n"] .. table.concat(lines, "\n")
            .. "\n|cffffd100" .. warrior.MACRO_AOE .. ":|r\n" .. table.concat(warrior.state.aoeLines or {}, "\n")) or "")
    end
    local function Rebuild() warrior.state.body = nil; warrior.SafeUpdate() end
    y = Check(page, y, L["Keep the DTH Warrior macro up to date"], L["Rewrites the macro after each fight, when you learn a spell or get a new stance, and when Battle Shout is about to run out. Turn it off to edit the macro yourself."],
        function() return warrior.Options().enabled end, function(on) warrior.Options().enabled = on; if on then Rebuild() end end)
    y = Check(page, y, L["Charge into fights"], L["Starts with Charge in Battle Stance (out of combat) or Intercept in Berserker Stance when the target is far enough away. Up close the button goes straight to the next ability."],
        function() return warrior.Options().charge end, function(on) warrior.Options().charge = on; Rebuild() end)
    y = Check(page, y, L["Show the next spell on the button"], L["The game's own macro icon shows the first spell that matches, not the one the press will cast. This puts the picture of the spell your next press will cast on the DTH Warrior button itself, in every stance."],
        function() return warrior.Options().buttonIcon end, function(on) warrior.Options().buttonIcon = on; warrior.RefreshButtons() end)
    y = Check(page, y, L["Show the next-ability icon"], L["While you have an enemy targeted or are in a fight, an icon shows what your button will cast next, how many enemies are on you and when Battle Shout is gone."],
        function() return warrior.Options().hint end, function(on) warrior.Options().hint = on end)
    y = Check(page, y, L["Log my fights"], L["Saves your last 300 fights: each cast with your rage, the target's health and how many enemies were on you, what the icon showed, error messages, who hit you and for how much, and whether you won. The game writes it to your SavedVariables file on /reload or logout, so the macro can be improved from real fights."],
        function() return warrior.Options().log end, function(on) warrior.Options().log = on end)
    Button(page, y, L["Single target on cursor"], L["Builds the DTH Warrior macro and picks it up so you can drop it on your action bar. Only out of combat."], function() warrior.PickUp() end)
    Button(page, y - 56, L["AoE on cursor"], L["Builds the DTH Warrior AoE macro and picks it up so you can drop it on your action bar. Only out of combat."], function() warrior.PickUp("aoe") end)
    local move = Button(page, y, L["Move the icon"], L["Shows the icon so you can drag it where you like. Click again to lock it."], function()
        warrior.SetHintUnlocked(not warrior.HintUnlocked())
    end, 184, 150)
    refreshers[#refreshers + 1] = function() move:SetText(warrior.HintUnlocked() and L["Lock the icon"] or L["Move the icon"]) end
    Button(page, y - 28, L["Build it now"], L["Rewrites the macro right away. Only out of combat."], Rebuild)
    local clear = Button(page, y - 28, L["Clear fight log"], L["Deletes every saved fight."], function() warrior.ClearLog() end, 184, 150)
    refreshers[#refreshers + 1] = function() clear:SetText(L["Clear fight log ("] .. warrior.FightCount() .. ")") end
end

-- The druid's macro view: same options as the warrior's, minus Charge.
local function BuildDruid(page)
    local druid = DufforthTweaksHelperDruid
    local y = -4
    y = Header(page, y, L["One button for your druid"])
    local function Text(height, font)
        local text = page:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        text:SetPoint("TOPLEFT", 12, y); text:SetWidth(K.PAGE_WIDTH - 34); text:SetJustifyH("LEFT")
        y = y - height
        return text
    end
    if not druid or not druid.state then
        Text(60):SetText(L["|cffff5555The druid part of the addon didn't load.|r Exit the game completely and start it again: a /reload doesn't load files that are new to an addon."])
        return
    end
    Text(70):SetText(L["|cffffd100How to use it:|r 1. Click |cffffd100Put it on my cursor|r. 2. Drop it on your action bar. 3. Press only that key in fights. It never changes your form: shift on your stance bar and the button fights in that form.\nIt's the |cffffd100DTH Druid|r macro (Esc > Macros > Character Specific Macros). After every fight the addon rewrites it for the spells and forms you know."])
    local status = Text(28)
    refreshers[#refreshers + 1] = function() status:SetText(druid.state.status or "") end
    local preview = Text(160, "GameFontDisableSmall")
    refreshers[#refreshers + 1] = function()
        if not druid.state.lines and not (InCombatLockdown and InCombatLockdown()) then druid.SafeUpdate() end
        local lines = druid.state.lines
        preview:SetText(lines and (L["The macro. Bear: Maul every press, Enrage and Demoralizing Roar once a fight, Swipe in a group. Cat: Tiger's Fury once, then Rake, Claw x3 and the finisher. Caster: Faerie Fire and Moonfire once, then Wrath. Bash and heals go on their own keys; the icon flashes red when to press them:\n"] .. table.concat(lines, "\n")) or "")
    end
    local function Rebuild() druid.state.body = nil; druid.SafeUpdate() end
    y = Check(page, y, L["Keep the DTH Druid macro up to date"], L["Rewrites the macro after each fight, when you learn a spell or a form, and when you join or leave a group. Turn it off to edit the macro yourself."],
        function() return druid.Options().enabled end, function(on) druid.Options().enabled = on; if on then Rebuild() end end)
    y = Check(page, y, L["Show the next spell on the button"], L["The game's own macro icon shows the first spell that matches, not the one the press will cast. This puts the picture of the spell your next press will cast on the DTH Druid button itself, in every form."],
        function() return druid.Options().buttonIcon end, function(on) druid.Options().buttonIcon = on; druid.RefreshButtons() end)
    y = Check(page, y, L["Show the next-ability icon"], L["While you have an enemy targeted or are in a fight, an icon shows what your button will cast next, your combo points in Cat Form and how many enemies are on you."],
        function() return druid.Options().hint end, function(on) druid.Options().hint = on end)
    y = Check(page, y, L["Log my fights"], L["Saves your last 300 fights: every spell the button tried, each cast with your form and combo points, what the icon showed, error messages and whether you won. The game writes it to your SavedVariables file on /reload or logout, so the macro can be improved from real fights."],
        function() return druid.Options().log end, function(on) druid.Options().log = on end)
    Button(page, y, L["Put it on my cursor"], L["Builds the DTH Druid macro and picks it up so you can drop it on your action bar. Only out of combat."], function() druid.PickUp() end)
    local move = Button(page, y, L["Move the icon"], L["Shows the icon so you can drag it where you like. Click again to lock it."], function()
        druid.SetHintUnlocked(not druid.HintUnlocked())
    end, 184, 150)
    refreshers[#refreshers + 1] = function() move:SetText(druid.HintUnlocked() and L["Lock the icon"] or L["Move the icon"]) end
    Button(page, y - 28, L["Build it now"], L["Rewrites the macro right away. Only out of combat."], Rebuild)
    local clear = Button(page, y - 28, L["Clear fight log"], L["Deletes every saved fight."], function() druid.ClearLog() end, 184, 150)
    refreshers[#refreshers + 1] = function() clear:SetText(L["Clear fight log ("] .. druid.FightCount() .. ")") end
end

-- The hunter's view: the fight log only (your macro stays yours; tools/analyze_hunter_fights.py reads the log).
local function BuildHunter(page)
    local hunter = DufforthTweaksHelperHunter
    local y = -4
    y = Header(page, y, L["One button for your hunter"])
    local function Text(height, font)
        local text = page:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        text:SetPoint("TOPLEFT", 12, y); text:SetWidth(K.PAGE_WIDTH - 34); text:SetJustifyH("LEFT")
        y = y - height
        return text
    end
    if not hunter or not hunter.BuildLines then
        Text(60):SetText(L["|cffff5555The hunter part of the addon didn't load.|r Exit the game completely and start it again: a /reload doesn't load files that are new to an addon."])
        return
    end
    Text(70):SetText(L["|cffffd100How to use it:|r 1. Click |cffffd100Put it on my cursor|r. 2. Drop it on your action bar. 3. Press it about twice a second in fights; no other keys needed.\nIt's the |cffffd100DTH Hunter|r macro (Esc > Macros > Character Specific Macros). After every fight the addon rewrites it for the spells you know."])
    local status = Text(28)
    refreshers[#refreshers + 1] = function() status:SetText(hunter.state.status or "") end
    local preview = Text(150, "GameFontDisableSmall")
    refreshers[#refreshers + 1] = function()
        if not hunter.state.lines and not (InCombatLockdown and InCombatLockdown()) then hunter.SafeUpdate() end
        local lines = hunter.state.lines
        preview:SetText(lines and (L["The macro. Pet attacks first, a hawk on the first press, Hunter's Mark while the hawk cooldown runs, then the second hawk. Cast Arcane Shot on its own key. Between pulls the addon plans the order from the hawks still out, so there's never a third hawk. Raptor Strike, Auto Shot and Mongoose Bite on every press:\n"] .. table.concat(lines, "\n")) or "")
    end
    local function Rebuild() hunter.state.body = nil; hunter.SafeUpdate() end
    y = Check(page, y, L["Keep the DTH Hunter macro up to date"], L["Rewrites the macro after each fight and when you learn a spell or a talent. Turn it off to edit the macro yourself."],
        function() return hunter.Options().enabled ~= false end, function(on) hunter.Options().enabled = on; if on then Rebuild() end end)
    y = Check(page, y, L["Show the next spell on the button"], L["The game's own macro icon shows the first spell in the macro, not the one the press will cast. This puts the picture of the spell your next press will cast on the DTH Hunter button itself (grey when it can't go yet)."],
        function() return hunter.Options().buttonIcon ~= false end, function(on) hunter.Options().buttonIcon = on; hunter.RefreshButtons() end)
    y = Check(page, y, L["Log my fights"], L["Saves your last 300 fights: every spell you sent, cast or had refused, hawks out, Hunter's Mark per target, Mongoose Bite chances, Auto Shots, your pet and whether you won. The game writes it on /reload or logout, so the macro can be improved from real fights."],
        function() return hunter.Options().log end, function(on) hunter.Options().log = on end)
    Button(page, y, L["Put it on my cursor"], L["Builds the DTH Hunter macro and picks it up so you can drop it on your action bar. Only out of combat."], function() hunter.PickUp() end)
    local clear = Button(page, y, L["Clear fight log"], L["Deletes every saved fight."], function() hunter.ClearLog() end, 184, 150)
    refreshers[#refreshers + 1] = function() clear:SetText(L["Clear fight log ("] .. hunter.FightCount() .. ")") end
    Button(page, y - 28, L["Build it now"], L["Rewrites the macro right away. Only out of combat."], Rebuild)
end

-- The paladin's macro view: Seal and Judgement loop; Hammer of Justice, a heal and a re-Seal on modifiers.
local function BuildPaladin(page)
    local pal = DufforthTweaksHelperPaladin
    local y = -4
    y = Header(page, y, L["One button for your paladin"])
    local function Text(height, font)
        local text = page:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        text:SetPoint("TOPLEFT", 12, y); text:SetWidth(K.PAGE_WIDTH - 34); text:SetJustifyH("LEFT")
        y = y - height
        return text
    end
    if not pal or not pal.state then
        Text(60):SetText(L["|cffff5555The paladin part of the addon didn't load.|r Exit the game completely and start it again: a /reload doesn't load files that are new to an addon."])
        return
    end
    Text(86):SetText(L["|cffffd100How to use it:|r 1. Click |cffffd100Put it on my cursor|r. 2. Drop it on your action bar. 3. Press only that key in fights: Seal, then Judgement as soon as it is ready, then Seal again.\nHold |cffffd100Shift|r for Hammer of Justice, |cffffd100Ctrl|r to heal yourself, |cffffd100Alt|r to put the Seal back up. Lay on Hands stays on its own key. Out of combat the first presses give you your Aura and Blessing."])
    local status = Text(28)
    refreshers[#refreshers + 1] = function() status:SetText(pal.state.status or "") end
    local preview = Text(130, "GameFontDisableSmall")
    refreshers[#refreshers + 1] = function()
        if not pal.state.lines and not (InCombatLockdown and InCombatLockdown()) then pal.SafeUpdate() end
        local lines = pal.state.lines
        preview:SetText(lines and (L["The macro:\n"] .. table.concat(lines, "\n")) or "")
    end
    local function Rebuild() pal.state.body = nil; pal.SafeUpdate() end
    y = Check(page, y, L["Keep the DTH Paladin macro up to date"], L["Rewrites the macro after each fight and when you learn a spell. Turn it off to edit the macro yourself."],
        function() return pal.Options().enabled end, function(on) pal.Options().enabled = on; if on then Rebuild() end end)
    y = Check(page, y, L["Use Seal of Command when I know it"], L["Seal of Command hits harder and costs more mana; it suits a slow two-handed weapon. Off keeps Seal of Righteousness. Your fight log shows which one works for you."],
        function() return pal.Options().command end, function(on) pal.Options().command = on; Rebuild() end)
    y = Check(page, y, L["Show the next spell on the button"], L["Puts the picture of the spell your next press will cast on the DTH Paladin button itself, in every bar slot that holds it."],
        function() return pal.Options().buttonIcon end, function(on) pal.Options().buttonIcon = on; pal.RefreshButtons() end)
    y = Check(page, y, L["Show the next-ability icon"], L["While you have an enemy targeted or are in a fight, an icon shows what your button will cast next, and asks for a heal, the stun or the Seal when you need them."],
        function() return pal.Options().hint end, function(on) pal.Options().hint = on end)
    y = Check(page, y, L["Log my fights"], L["Saves your last 300 fights: every cast with whether your Seal and the Judgement were up, your mana, error messages and whether you won. The game writes it to your SavedVariables file on /reload or logout."],
        function() return pal.Options().log end, function(on) pal.Options().log = on end)
    Button(page, y, L["Put it on my cursor"], L["Builds the DTH Paladin macro and picks it up so you can drop it on your action bar. Only out of combat."], function() pal.PickUp() end)
    local move = Button(page, y, L["Move the icon"], L["Shows the icon so you can drag it where you like. Click again to lock it."], function()
        pal.SetHintUnlocked(not pal.HintUnlocked())
    end, 184, 150)
    refreshers[#refreshers + 1] = function() move:SetText(pal.HintUnlocked() and L["Lock the icon"] or L["Move the icon"]) end
    Button(page, y - 28, L["Build it now"], L["Rewrites the macro right away. Only out of combat."], Rebuild)
    local clear = Button(page, y - 28, L["Clear fight log"], L["Deletes every saved fight."], function() pal.ClearLog() end, 184, 150)
    refreshers[#refreshers + 1] = function() clear:SetText(L["Clear fight log ("] .. pal.FightCount() .. ")") end
end

-- The shaman's macro view: Flame Shock once, Lightning Bolt; Earth Shock, a heal and the shield on modifiers.
local function BuildShaman(page)
    local pal = DufforthTweaksHelperShaman
    local y = -4
    y = Header(page, y, L["One button for your shaman"])
    local function Text(height, font)
        local text = page:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        text:SetPoint("TOPLEFT", 12, y); text:SetWidth(K.PAGE_WIDTH - 34); text:SetJustifyH("LEFT")
        y = y - height
        return text
    end
    if not pal or not pal.state then
        Text(60):SetText(L["|cffff5555The shaman part of the addon didn't load.|r Exit the game completely and start it again: a /reload doesn't load files that are new to an addon."])
        return
    end
    Text(86):SetText(L["|cffffd100How to use it:|r 1. Click |cffffd100Put it on my cursor|r. 2. Drop it on your action bar. 3. Press only that key in fights: Flame Shock once, then Lightning Bolt on every press.\nHold |cffffd100Shift|r for Earth Shock (interrupt), |cffffd100Ctrl|r to heal yourself, |cffffd100Alt|r to put Lightning Shield back up. Totems and Ancestral Spirit stay on their own keys. Out of combat the first press gives you Lightning Shield."])
    local status = Text(28)
    refreshers[#refreshers + 1] = function() status:SetText(pal.state.status or "") end
    local preview = Text(130, "GameFontDisableSmall")
    refreshers[#refreshers + 1] = function()
        if not pal.state.lines and not (InCombatLockdown and InCombatLockdown()) then pal.SafeUpdate() end
        local lines = pal.state.lines
        preview:SetText(lines and (L["The macro:\n"] .. table.concat(lines, "\n")) or "")
    end
    local function Rebuild() pal.state.body = nil; pal.SafeUpdate() end
    y = Check(page, y, L["Keep the DTH Shaman macro up to date"], L["Rewrites the macro after each fight and when you learn a spell. Turn it off to edit the macro yourself."],
        function() return pal.Options().enabled end, function(on) pal.Options().enabled = on; if on then Rebuild() end end)
    y = Check(page, y, L["Cast Flame Shock once a fight"], L["Flame Shock costs mana and only pays off in longer fights. Turn it off to cast only Lightning Bolt. Your fight log shows how long fights last."],
        function() return pal.Options().shock end, function(on) pal.Options().shock = on; Rebuild() end)
    y = Check(page, y, L["Show the next spell on the button"], L["Puts the picture of the spell your next press will cast on the DTH Shaman button itself, in every bar slot that holds it."],
        function() return pal.Options().buttonIcon end, function(on) pal.Options().buttonIcon = on; pal.RefreshButtons() end)
    y = Check(page, y, L["Show the next-ability icon"], L["While you have an enemy targeted or are in a fight, an icon shows what your button will cast next, and asks for a heal, the interrupt or the shield when you need them."],
        function() return pal.Options().hint end, function(on) pal.Options().hint = on end)
    y = Check(page, y, L["Log my fights"], L["Saves your last 300 fights: every cast with whether your shield and the Flame Shock were up, your mana, error messages and whether you won. The game writes it to your SavedVariables file on /reload or logout."],
        function() return pal.Options().log end, function(on) pal.Options().log = on end)
    Button(page, y, L["Put it on my cursor"], L["Builds the DTH Shaman macro and picks it up so you can drop it on your action bar. Only out of combat."], function() pal.PickUp() end)
    local move = Button(page, y, L["Move the icon"], L["Shows the icon so you can drag it where you like. Click again to lock it."], function()
        pal.SetHintUnlocked(not pal.HintUnlocked())
    end, 184, 150)
    refreshers[#refreshers + 1] = function() move:SetText(pal.HintUnlocked() and L["Lock the icon"] or L["Move the icon"]) end
    Button(page, y - 28, L["Build it now"], L["Rewrites the macro right away. Only out of combat."], Rebuild)
    local clear = Button(page, y - 28, L["Clear fight log"], L["Deletes every saved fight."], function() pal.ClearLog() end, 184, 150)
    refreshers[#refreshers + 1] = function() clear:SetText(L["Clear fight log ("] .. pal.FightCount() .. ")") end
end

K.BuildWarrior, K.BuildDruid, K.BuildHunter, K.BuildPaladin, K.BuildShaman = BuildWarrior, BuildDruid, BuildHunter, BuildPaladin, BuildShaman
