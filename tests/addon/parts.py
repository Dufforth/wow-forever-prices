"""Big addon files are split into several (load order = the .toc order). Tests that load one by name
load all its parts, in order, through expand()."""

PARTS = {
    "Fishing.lua": ["Fishing.lua", "FishingGame.lua", "FishingCatch.lua", "FishingPanel.lua", "FishingTimer.lua"],
    "Grind.lua": ["Grind.lua", "GrindLog.lua", "GrindGame.lua", "GrindPanel.lua", "GrindKills.lua"],
    "Guide.lua": ["Guide.lua", "GuideSteps.lua", "GuideExtras.lua"],
    "Leveling.lua": ["Leveling.lua", "LevelingGame.lua", "LevelingPanel.lua", "LevelingBuy.lua", "LevelingEnchant.lua", "LevelingDone.lua", "LevelingCraft.lua", "LevelingUI.lua"],
    "GuideRx.lua": ["GuideRx.lua", "GuideRxPoints.lua", "GuideRxText.lua"],
    "GuideUI.lua": ["GuideUI.lua", "GuideUIFlight.lua", "GuideUIMap.lua", "GuideUIData.lua", "GuideUIBox.lua", "GuideUIList.lua", "GuideUIMenu.lua", "GuideUIArrow.lua"],
    "Gear.lua": ["GearSpec.lua", "Gear.lua"],
    "Crafts.lua": ["Crafts.lua", "CraftsData.lua"],
    "Crafting.lua": ["Crafting.lua", "CraftingView.lua", "CraftingStock.lua", "CraftingTab.lua"],
    "GameplayLog.lua": ["GameplayLog.lua", "GameplayLogGame.lua", "GameplayLogEvents.lua"],
    "GameplayAdvisor.lua": ["GameplayAdvisor.lua", "GameplayAdvisorSummary.lua"],
    "Rested.lua": ["Rested.lua", "WorldBuffs.lua", "AltsData.lua", "AltsTable.lua"],
    "Warrior.lua": ["OneButton.lua", "Warrior.lua", "WarriorMacro.lua", "WarriorNext.lua", "WarriorHint.lua", "WarriorLog.lua"],
}


def names(name):
    return PARTS.get(name, [name])


def expand(files):
    return [p for f in files for p in names(f)]
