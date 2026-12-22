-- Posted auctions of every character (user, 2026-12-01: "in the alt window i want to see when my posted items in the
-- AH already expired to login and repost again"). Saves, per character, each listing and when it ends: from your own
-- posting, corrected by your auction list on every auction house visit, confirmed by the expired and sold mail. The
-- Alts tab shows one row per character. It only reads: it never posts, buys or cancels, and never writes to chat.
-- Forever has the modern auction house (C_AuctionHouse) with 2, 8 and 24 hour auctions.
local L = DufforthTweaksHelperL or setmetatable({}, { __index = function(_, k) return k end })
local A = {}
DufforthTweaksHelperAuctions = A

A.HOURS = { 2, 8, 24 }          -- the posting call's duration 1, 2, 3
A.SOON = 3600
A.MAIL_DAYS = 30                -- how long the game keeps auction mail
A.GRACE = 60                    -- a just posted auction may not be in the list yet
A.MAX_ROWS = 20
-- Seconds left for the game's four bands: under 30 min, up to 2 h, up to 12 h, longer.
A.BANDS = { [0] = { 0, 1800 }, [1] = { 1800, 7200 }, [2] = { 7200, 43200 }, [3] = { 43200, 172800 } }
local ROW_H, DAY = 18, 86400

local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function Now() return time and time() or 0 end

function A.Store()
    DufforthTweaksHelperDB = DufforthTweaksHelperDB or {}
    DufforthTweaksHelperDB.auctions = DufforthTweaksHelperDB.auctions or {}
    return DufforthTweaksHelperDB.auctions
end

local function Mine()
    local key, name = DufforthTweaksHelperRested.Key()
    local store = A.Store()
    store[key] = store[key] or {}
    local c = store[key]
    c.name = name
    c.list, c.gone = c.list or {}, c.gone or {}
    c.mail = c.mail or { sold = {}, expired = {} }
    return c
end

local function ItemName(id, link)
    local name = type(link) == "string" and link:match("%[(.-)%]")
    if name then return name end
    return id and C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id) or nil
end

function A.IsExpired(e, now) return e.expired or (e.ends or 0) <= now end

-- ---- Posting ----
local pending

-- The posting call was made; the game answers with AUCTION_HOUSE_AUCTION_CREATED when the auction exists.
function A.Posting(location, duration, quantity)
    local hours = A.HOURS[Plain(duration) or 0]
    if not (hours and location and C_Item and C_Item.GetItemID) then return end
    if C_Item.DoesItemExist and not C_Item.DoesItemExist(location) then return end
    local id = Plain(C_Item.GetItemID(location))
    if not id then return end
    local link = C_Item.GetItemLink and C_Item.GetItemLink(location)
    pending = { item = id, name = ItemName(id, link), qty = Plain(quantity) or 1, hours = hours }
end

-- Reposting an item answers for that many of its expired ones.
local function Reposted(c, item, name, qty, now)
    local k = 1
    while k <= #c.list and qty > 0 do
        local e = c.list[k]
        -- an entry known only from its mail has no item id, just the name
        if (e.item == item or (not e.item and e.name == name)) and A.IsExpired(e, now) then
            qty = qty - (e.qty or 1)
            table.remove(c.list, k)
        else
            k = k + 1
        end
    end
end

function A.Created(auctionID)
    local p = pending
    if not p then return end -- the other auctions of a stack posted one by one: already counted
    pending = nil
    local c, now = Mine(), Now()
    Reposted(c, p.item, p.name, p.qty, now)
    c.list[#c.list + 1] = { id = Plain(auctionID), item = p.item, name = p.name, qty = p.qty, hours = p.hours,
        posted = now, ends = now + p.hours * 3600 }
end

-- Mails that are not sales or expiries. The subject (inbox) or the game's chat line says which one.
local OTHER = {
    { "won", "AUCTION_WON_MAIL_SUBJECT", "Auction won: %s", "ERR_AUCTION_WON_S", "You won an auction for %s" },
    { "outbid", "AUCTION_OUTBID_MAIL_SUBJECT", "Outbid on %s", "ERR_AUCTION_OUTBID_S", "You have been outbid on %s." },
    { "cancelled", "AUCTION_REMOVED_MAIL_SUBJECT", "Auction canceled: %s" },
}
local function Bump(c, kind)
    c.other = c.other or {}
    local o = c.other[kind] or { n = 0 }
    o.n, c.other[kind] = o.n + 1, o
end

function A.Cancelled(auctionID)
    local c = Mine()
    for k = #c.list, 1, -1 do
        if auctionID and auctionID ~= 0 and c.list[k].id == auctionID then table.remove(c.list, k); Bump(c, "cancelled") end
    end
end

-- ---- The auction house's list of your auctions ----
-- A sale whose money is not seen in the mail yet (the game sends it about an hour after the sale).
local function Sale(c, now)
    c.sales = c.sales or {}
    c.sales[#c.sales + 1] = now
end

-- Units dropped before their sold mail was read, so that mail doesn't take them off twice.
local function Gone(c, name, units)
    if name and units > 0 then c.gone[name] = (c.gone[name] or 0) + units end
end

-- Corrects a saved end time with what the list says: the exact seconds, else its band.
local function Correct(e, info, now)
    local left = Plain(info.timeLeftSeconds)
    local band = A.BANDS[Plain(info.timeLeft) or -1]
    if left then
        e.ends = now + left
    elseif band then
        local guess = e.ends and e.ends - now
        if not guess then
            e.ends = now + (band[1] > 0 and band[1] or band[2])
        elseif guess < band[1] or guess > band[2] then
            e.ends = now + math.max(band[1], math.min(band[2], guess))
        end
    end
    e.expired, e.mailed, e.mailBy, e.collected = nil, nil, nil, nil
end

-- `owned`: the game's auction infos. Sold and cancelled ones leave; ended ones stay as expired until reposted.
function A.Sync(owned)
    local c, now = Mine(), Now()
    local used, active, kept = {}, {}, {}
    for _, info in ipairs(owned) do
        if info.status ~= 1 then active[#active + 1] = info end -- 1: sold, its money is on the way
    end
    local match = {}
    for k, info in ipairs(active) do
        for _, e in ipairs(c.list) do
            if not used[e] and e.id and e.id == info.auctionID then match[k], used[e] = e, true; break end
        end
    end
    for k, info in ipairs(active) do
        local item = info.itemKey and info.itemKey.itemID
        if not match[k] then
            for _, e in ipairs(c.list) do
                if not used[e] and not e.id and e.item == item then match[k], used[e] = e, true; break end
            end
        end
        local e = match[k] or { item = item }
        e.name = ItemName(item, info.itemLink) or e.name
        if match[k] and e.id == info.auctionID and info.quantity then Gone(c, e.name, (e.qty or 1) - info.quantity) end -- part of it sold
        e.id, e.qty = info.auctionID, info.quantity or e.qty or 1
        Correct(e, info, now)
        kept[#kept + 1] = e
    end
    local soldIDs = {}
    for _, info in ipairs(owned) do
        if info.status == 1 and info.auctionID then soldIDs[info.auctionID] = true end
    end
    for _, e in ipairs(c.list) do
        if not used[e] then
            if e.id and soldIDs[e.id] then
                Gone(c, e.name, e.qty or 1)
                Sale(c, now)
            elseif A.IsExpired(e, now) or now - (e.posted or 0) < A.GRACE then
                kept[#kept + 1] = e
            else
                Gone(c, e.name, e.qty or 1) -- left before its time: sold or cancelled
                Sale(c, now) -- a cancel was removed already, by its own event
            end
        end
    end
    c.list, c.visited = kept, now
end

function A.ReadOwned()
    local ah = C_AuctionHouse
    if not (ah and ah.GetNumOwnedAuctions and ah.GetOwnedAuctionInfo) then return end
    if ah.HasFullOwnedAuctionResults and not ah.HasFullOwnedAuctionResults() then return end
    local owned = {}
    for i = 1, ah.GetNumOwnedAuctions() or 0 do
        local info = ah.GetOwnedAuctionInfo(i)
        if info then owned[#owned + 1] = info end
    end
    A.Sync(owned)
end

-- ---- The mailbox ----
local function Pattern(subject)
    local escaped = subject:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%s", "(.+)")
    return "^" .. escaped .. "$"
end

local function MailItem(text, subject)
    local name = text and text:match(Pattern(subject))
    if not name then return nil end
    local base, qty = name:match("^(.-) %((%d+)%)$")
    return base or name, tonumber(qty) or 1
end

-- `units` of `name` were bought: they leave the saved listings (a part of a stack leaves the rest listed).
local function Sold(c, name, units, now)
    local dropped = math.min(units, c.gone[name] or 0) -- already off the list
    if dropped > 0 then c.gone[name], units = c.gone[name] - dropped, units - dropped end
    while units > 0 do
        local pick
        for k, e in ipairs(c.list) do
            if e.name == name and not e.mailed and (not pick or (not A.IsExpired(e, now) and A.IsExpired(c.list[pick], now))) then
                pick = k
            end
        end
        if not pick then return end
        local e = c.list[pick]
        local take = math.min(units, e.qty or 1)
        units, e.qty = units - take, (e.qty or 1) - take
        if e.qty <= 0 then table.remove(c.list, pick) end
    end
end

-- The game's own "A buyer has been found" line, while that character is online. Its sold mail comes later.
function A.Buyer(message)
    for _, k in ipairs(OTHER) do
        if k[4] and MailItem(Plain(message), _G[k[4]] or k[5]) then Bump(Mine(), k[1]); return end
    end
    local name = MailItem(Plain(message), ERR_AUCTION_SOLD_S or "A buyer has been found for your auction of %s.")
    if not name then return end
    local c = Mine()
    for _, e in ipairs(c.list) do
        if e.name == name and not e.mailed then
            Sold(c, name, 1, Now())
            Gone(c, name, 1)
            Sale(c, Now())
            return
        end
    end
end

-- `days`: the mails of this item in the inbox now, as days left; `new`: how many of them were not seen before.
local function Expired(c, name, days, new, now)
    local mine = {}
    for _, e in ipairs(c.list) do if e.name == name then mine[#mine + 1] = e end end
    table.sort(mine, function(a, b) return (a.ends or 0) < (b.ends or 0) end)
    table.sort(days)
    local d = 0
    local function mark(e)
        d = d + 1
        local arrived = now - math.floor((A.MAIL_DAYS - days[d]) * DAY)
        if not e.ends or e.ends > now then e.ends = arrived end
        e.expired, e.mailed, e.mailBy, e.collected = true, true, now + math.floor(days[d] * DAY), nil
    end
    for _, e in ipairs(mine) do -- the ones already matched to a mail
        if e.mailed and not e.collected then
            if d < #days then mark(e) else e.mailBy, e.collected = nil, true end
        end
    end
    for _, e in ipairs(mine) do
        if new > 0 and not e.mailed and d < #days then mark(e); new = new - 1 end
    end
    while new > 0 and d < #days do -- posted without the addon seeing it
        local e = { name = name, qty = 1 }
        c.list[#c.list + 1] = e
        mark(e); new = new - 1
    end
end

-- Safe to run again on the same inbox: only mails above the count seen last time are new.
function A.ReadMail()
    if not (GetInboxNumItems and GetInboxHeaderInfo) then return end
    local expiredText = AUCTION_EXPIRED_MAIL_SUBJECT or "Auction expired: %s"
    local soldText = AUCTION_SOLD_MAIL_SUBJECT or "Auction successful: %s"
    local shown, total = GetInboxNumItems()
    local sold, expired, other, soldBy = {}, {}, {}, nil
    for i = 1, shown or 0 do
        local _, _, _, subject, _, _, daysLeft = GetInboxHeaderInfo(i)
        subject = Plain(subject)
        local name, qty = MailItem(subject, soldText)
        if name then
            local mail = name .. "\n" .. qty
            sold[mail] = (sold[mail] or 0) + 1
            soldBy = math.min(soldBy or math.huge, Now() + math.floor((Plain(daysLeft) or A.MAIL_DAYS) * DAY))
        else
            name = MailItem(subject, expiredText)
            if name then
                expired[name] = expired[name] or {}
                table.insert(expired[name], Plain(daysLeft) or A.MAIL_DAYS)
            end
            for _, k in ipairs(OTHER) do
                if MailItem(subject, _G[k[2]] or k[3]) then
                    local o = other[k[1]] or { n = 0 }
                    local by = Now() + math.floor((Plain(daysLeft) or A.MAIL_DAYS) * DAY)
                    o.n, o.by, other[k[1]] = o.n + 1, math.min(o.by or by, by), o
                end
            end
        end
    end
    local c, now = Mine(), Now()
    local partial = (total or shown or 0) > (shown or 0) -- more mail than the inbox shows
    for mail, n in pairs(sold) do
        local name, qty = mail:match("^(.*)\n(%d+)$")
        local new = n - (c.mail.sold[mail] or 0)
        if new > 0 then
            Sold(c, name, new * tonumber(qty), now)
            for _ = 1, new do if c.sales then table.remove(c.sales, 1) end end -- now counted as a mail
        end
    end
    local names = {}
    for name in pairs(expired) do names[name] = true end
    for _, e in ipairs(c.list) do if e.mailed and e.name then names[e.name] = true end end
    local seen = { sold = {}, expired = {} }
    for name, n in pairs(sold) do seen.sold[name] = n end
    for name in pairs(names) do
        local days = expired[name] or {}
        local new = math.max(0, #days - (c.mail.expired[name] or 0))
        if #days > 0 or not partial then Expired(c, name, days, new, now) end
    end
    for name, days in pairs(expired) do seen.expired[name] = #days end
    if partial then
        for kind, counts in pairs(c.mail) do
            for name, n in pairs(counts) do seen[kind][name] = math.max(n, seen[kind][name] or 0) end
        end
    end
    c.mail = seen
    if partial then
        for kind, o in pairs(c.other or {}) do
            if not other[kind] or other[kind].n < o.n then other[kind] = o end
        end
    end
    c.other, c.soldBy = other, soldBy
    if not partial then
        -- The whole inbox was read: what ended and has no mail here was already taken, and so was old sale money.
        for _, e in ipairs(c.list) do
            if not e.mailed and not e.collected and e.ends and e.ends < now - A.GRACE and not expired[e.name] then
                e.collected = true
            end
        end
        for k = #(c.sales or {}), 1, -1 do
            if now - c.sales[k] > 3600 + A.GRACE then table.remove(c.sales, k) end
        end
    end
end

-- ---- What the Alts tab shows ----
-- Right-click on a row: forget that character's expired ones (you are not reposting them).
function A.Forget(key)
    local c = A.Store()[key]
    if not c then return end
    local now = Now()
    for k = #(c.list or {}), 1, -1 do
        if A.IsExpired(c.list[k], now) then table.remove(c.list, k) end
    end
    c.sales, c.other, c.soldBy = nil, nil, nil
    if c.mail then c.mail.sold = {} end
end

-- One character's numbers. `data` is nil when nothing was ever saved for it.
function A.Summary(data, now)
    -- Only what waits in the mail counts (user, 2026-12-05: "i need to know when an item is expired or sold"):
    -- expired = its mail was seen; ended = time is up, sold or expired not known yet; money = sales not picked up.
    -- What was taken from the mail is forgotten: reposted, sold to a vendor or disenchanted, it is not tracked.
    local out = { up = 0, expired = 0, ended = 0, money = 0, soon = 0, known = data ~= nil, items = {} }
    for _, n in pairs(data and data.mail and data.mail.sold or {}) do out.money = out.money + n end
    out.money = out.money + #(data and data.sales or {})
    for _, k in ipairs(OTHER) do
        local o = data and data.other and data.other[k[1]]
        out[k[1]] = o and (not o.by or o.by > now) and o.n or 0
        out[k[1] .. "By"] = o and o.by or nil
    end
    out.soldBy = data and data.soldBy or nil
    for k = #(data and data.list or {}), 1, -1 do
        local e = data.list[k]
        if A.IsExpired(e, now) and now - (e.ends or now) > A.MAIL_DAYS * DAY then
            table.remove(data.list, k) -- the game has deleted its mail
        end
    end
    for _, e in ipairs(data and data.list or {}) do
        if not e.collected then out.items[#out.items + 1] = e end
        if e.collected then
        elseif A.IsExpired(e, now) then
            if e.mailed then out.expired = out.expired + 1 else out.ended = out.ended + 1 end
            if e.mailBy then out.expiredBy = math.min(out.expiredBy or e.mailBy, e.mailBy) end
        else
            out.up = out.up + 1
            if e.ends - now <= A.SOON then out.soon = out.soon + 1 end
            if not out.next or e.ends - now < out.next then out.next = e.ends - now end
        end
    end
    table.sort(out.items, function(a, b) return (a.ends or 0) < (b.ends or 0) end)
    return out
end

-- Something to pick up in this character's mail.
-- The expiry alerts can be switched off in Settings (then only the counts stay).
function A.AlertsOn()
    local S = DufforthTweaksHelperSettings
    return not S or S.On("auctionAlerts")
end
function A.Waiting(row)
    return A.AlertsOn() and row.expired + row.ended + row.money + (row.won or 0) + (row.outbid or 0) + (row.cancelled or 0) > 0
end

-- Every character the Alts tab knows. With `top`, the ones to log in for come first, then the soonest to end.
function A.Rows(me, now, top)
    local names = {}
    local rested = DufforthTweaksHelperDB and DufforthTweaksHelperDB.rested
    local classes = {}
    for key, c in pairs(rested and rested.chars or {}) do names[key] = c.name or key; classes[key] = c["class"] end
    for key, c in pairs(DufforthTweaksHelperDB and DufforthTweaksHelperDB.cooldowns or {}) do names[key] = c.name or key end
    local store = A.Store()
    for key, c in pairs(store) do names[key] = c.name or key end
    local rows = {}
    for key, name in pairs(names) do
        local row = A.Summary(store[key], now)
        row.key, row.char, row.me, row.class = key, name, key == me, classes[key]
        rows[#rows + 1] = row
    end
    local function rank(r)
        if A.Waiting(r) then return 1 end
        if r.soon > 0 and A.AlertsOn() then return 2 end
        if r.up > 0 then return 3 end
        return r.known and 4 or 5
    end
    table.sort(rows, function(a, b)
        if top then
            local ra, rb = rank(a), rank(b)
            if ra ~= rb then return ra < rb end
            if a.next ~= b.next then return (a.next or math.huge) < (b.next or math.huge) end
        end
        if a.char ~= b.char then return a.char < b.char end
        return a.key < b.key
    end)
    return rows
end

function A.OnTop()
    return not (DufforthTweaksHelperDB and DufforthTweaksHelperDB.auctionsOnTop == false)
end

-- Names with expired auctions, and their keys.
function A.ToRepost(me, now)
    local names, keys = {}, {}
    for _, row in ipairs(A.Rows(me, now, true)) do
        if A.Waiting(row) then names[#names + 1] = row.char; keys[row.key] = true end
    end
    return names, keys
end

local function When(t)
    return date and date("%b %d %H:%M", t) or tostring(t)
end

-- The Mail hover: what waits in the mail, by kind, the first pick-up deadline and what is still listed, as a few
-- labelled lines (user, 2026-12-20: "some of them are showing to much information").
function A.RowTip(row, now)
    local R = DufforthTweaksHelperRested
    local lines = { R.TipRow(R.ClassName(row.char, row["class"]), L["Mail"]) }
    local by
    local function due(t) if t and (not by or t < by) then by = t end end
    local function kind(n, color, label, text, t)
        if (n or 0) <= 0 then return end
        lines[#lines + 1] = R.TipRow(label, R.Paint(color, string.format(text, n)))
        due(t)
    end
    kind(row.money, "good", L["Money"], L["%d sales"], row.soldBy)
    kind(row.won, "good", L["Won"], L["%d auctions"], row.wonBy)
    kind(row.outbid, "soon", L["Outbid"], L["%d, money back"], row.outbidBy)
    kind(row.cancelled, "soon", L["Cancelled"], L["%d auctions"], row.cancelledBy)
    kind(row.ended, "soon", L["Ended"], L["%d, not read yet"])
    local expired, listed, next = {}, 0, nil
    for _, e in ipairs(row.items) do
        if A.IsExpired(e, now) then
            if not e.collected then
                expired[#expired + 1] = (e.name or L["Unknown item"]) .. ((e.qty or 1) > 1 and (" x" .. e.qty) or "")
                due(e.mailBy)
            end
        else
            listed = listed + 1
            if not next or e.ends < next then next = e.ends end
        end
    end
    if #expired > 0 then
        local shown = table.concat(expired, ", ", 1, math.min(3, #expired))
        if #expired > 3 then shown = shown .. string.format(L[" +%d more"], #expired - 3) end
        lines[#lines + 1] = R.TipRow(L["Expired"], R.Paint("full", shown))
    end
    if by then lines[#lines + 1] = R.TipRow(L["Pick up by"], When(by)) end
    if not row.known then
        lines[#lines + 1] = R.Paint("low", L["Visit the AH on this character once"])
    elseif listed > 0 then
        local left = next - now
        lines[#lines + 1] = R.TipRow(L["Still listed"], string.format(L["%d, next ends in %s"], listed,
            left <= A.SOON and R.Paint("soon", R.Duration(left)) or R.Duration(left)))
    elseif #lines == 1 then
        lines[#lines + 1] = R.Paint("low", L["Nothing listed."])
    end
    if A.Waiting(row) then lines[#lines + 1] = R.TipNote(L["Right-click: already picked up"]) end
    return table.concat(lines, "\n")
end

-- ---- Events ----
function A.OnEvent(_, event, arg)
    if not DufforthTweaksHelperRested then return end
    if event == "AUCTION_HOUSE_SHOW" then
        local ah = C_AuctionHouse
        if ah and ah.QueryOwnedAuctions and C_Timer and C_Timer.After then
            C_Timer.After(1, function() pcall(ah.QueryOwnedAuctions, {}) end) -- only asks for your own list
        end
    elseif event == "OWNED_AUCTIONS_UPDATED" then
        pcall(A.ReadOwned)
    elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
        pcall(A.Created, arg)
    elseif event == "AUCTION_CANCELED" then
        pcall(A.Cancelled, arg)
    elseif event == "CHAT_MSG_SYSTEM" then
        pcall(A.Buyer, arg)
    elseif event == "MAIL_INBOX_UPDATE" then
        pcall(A.ReadMail)
    end
end

-- Watches the game's posting calls (after them; it never makes one).
function A.Hook()
    if not (hooksecurefunc and C_AuctionHouse) then return end
    for _, name in ipairs({ "PostItem", "PostCommodity", "ConfirmPostItem", "ConfirmPostCommodity" }) do
        if C_AuctionHouse[name] then
            hooksecurefunc(C_AuctionHouse, name, function(location, duration, quantity)
                pcall(A.Posting, location, duration, quantity)
            end)
        end
    end
end

if CreateFrame then
    local f = CreateFrame("Frame")
    for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "OWNED_AUCTIONS_UPDATED", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_CANCELED",
        "MAIL_INBOX_UPDATE", "CHAT_MSG_SYSTEM" }) do
        pcall(f.RegisterEvent, f, e)
    end
    f:SetScript("OnEvent", A.OnEvent)
    A.Hook()
end
