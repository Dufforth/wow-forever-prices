"""Big addon files are split into several (load order = the .toc order). Tests that load one by name
load all its parts, in order, through expand()."""

PARTS = {
    "Fishing.lua": ["Fishing.lua", "FishingGame.lua", "FishingCatch.lua", "FishingPanel.lua"],
    "Grind.lua": ["Grind.lua", "GrindLog.lua", "GrindGame.lua", "GrindPanel.lua", "GrindKills.lua"],
    "Guide.lua": ["Guide.lua", "GuideSteps.lua", "GuideExtras.lua"],
    "Leveling.lua": ["Leveling.lua", "LevelingGame.lua", "LevelingPanel.lua", "LevelingCraft.lua", "LevelingUI.lua"],
    "GuideRx.lua": ["GuideRx.lua", "GuideRxPoints.lua", "GuideRxText.lua"],
    "GuideUI.lua": ["GuideUI.lua", "GuideUIMap.lua", "GuideUIData.lua", "GuideUIBox.lua", "GuideUIList.lua", "GuideUIMenu.lua", "GuideUIArrow.lua"],
    "Crafts.lua": ["Crafts.lua", "CraftsData.lua"],
    "Warrior.lua": ["Warrior.lua", "WarriorMacro.lua", "WarriorNext.lua", "WarriorHint.lua", "WarriorLog.lua"],
}


def names(name):
    return PARTS.get(name, [name])


def expand(files):
    return [p for f in files for p in names(f)]
