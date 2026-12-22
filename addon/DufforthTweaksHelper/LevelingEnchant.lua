-- Leveling (Professions tab): enchants (LevelingData rows with product 0). They make no item: you cast one on a
-- piece of gear, again and again, and each cast replaces the enchant (user: "a recipe I can use on an item over and
-- over again"). The addon never picks the item or confirms the replacement: you do both in the game's window.

local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local Lv = DufforthTweaksHelperLeveling._

Lv.ROD = 13 -- the rod item the enchant needs, when the game data names one

function Lv.IsEnchant(r) return r[Lv.PRODUCT] == 0 end

function Lv.RowIcon(r)
    if not Lv.IsEnchant(r) then return Lv.ItemIcon(r[Lv.PRODUCT]) end
    local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(r[Lv.SPELL])
    return icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

function Lv.RowLink(r)
    return Lv.IsEnchant(r) and ("spell:" .. r[Lv.SPELL]) or ("item:" .. r[Lv.PRODUCT])
end

local function RodName(r)
    local rod = r[Lv.ROD]
    if not rod then return nil end
    local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(rod)
    return name or ("Item " .. rod)
end

-- How the enchant levels the skill, in the step's tooltip.
function Lv.EnchantTooltip(r)
    if not Lv.IsEnchant(r) then return end
    GameTooltip:AddLine(L["Cast it on the same item again and again: each cast replaces the enchant and you keep nothing to sell."], 0.35, 1, 0.7, true)
    local rod = RodName(r)
    if rod then GameTooltip:AddLine(string.format(L["Needs in your bags: %s"], rod), 0.8, 0.8, 0.8, true) end
end

-- The step row's second and third text.
function Lv.EnchantLine(line, s)
    line.sub:SetText(string.format(L["|cffffffff%d casts|r on the same item, again and again. %s"], s.crafts, Lv.LearnLine(s.candidate)))
    line.detail:SetText(L["|cffff8040gold lost|r"])
end

-- The Craft button of an enchant step. `found`: the recipe in the open window (Lv.FindOpenRecipe).
function Lv.EnchantCraftState(step, found)
    local r = step.recipe
    local available = math.max(found.available, Lv.CanMake(r))
    if available < 1 then
        return { label = L["No mats"], enabled = false, tip = { L["You don't have the materials for one "] .. r[Lv.NAME] .. L[". The rows under this step say what's missing."] } }
    end
    local words = L["Cast it on the same item again and again: each cast replaces the enchant and you keep nothing to sell."]
    if found.once then -- the older Craft window: the game then asks for the item
        return { label = L["Craft "] .. 1, enabled = Lv.Now() >= Lv.busyUntil, tip = { words },
            run = function() found.craft(1); Lv.busyUntil = Lv.Now() + 1.5 end }
    end
    local open = C_TradeSkillUI and C_TradeSkillUI.OpenRecipe
    return {
        label = L["Show"], enabled = open ~= nil,
        tip = { L["Shows it in your window: pick the item there and press the game's Enchant button."], words },
        run = open and function() open(r[Lv.SPELL]) end or nil,
    }
end
