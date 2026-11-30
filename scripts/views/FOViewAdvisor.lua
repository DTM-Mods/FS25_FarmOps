-- FOViewAdvisor: the Advisor module (money advice). Every figure is an estimate of FOAdvisor (scripts/data/FOAdvisor.lua);
-- the cards say how it is made.
--   overview  the advice at a glance: the three crops with the best margin, the best farmland deal, the loan advice and
--             the price alerts at their target; every row opens its tab
--   margins   every crop the farm can grow: yield, price, revenue, costs, margin per ha and per hour of work;
--             Extra 2 switches the price basis (best now / recorded average / best month)
--   land      farmland for sale ranked by payback (best crop's margin x field area); show on the map, buy (Fields)
--   loan      the loan, the rate the game charges, interest per day / month / year, how much to repay or borrow
--   alerts    the farm's price alerts (FOShared kind "priceAlert"): add, change target, change direction, delete
-- Integration: FOViewPlan (suggest / why rank by FOAdvisor.getCropMargin), FOViewMarket (Prices: "Price alert").

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

FOViewAdvisor = FOViewAdvisor or {}

local function perHa(money)
    return T("ui_perHa", F.formatMoney(money or 0))
end

local function perHour(money)
    if money == nil then
        return "-"
    end
    return T("adv_perHour", F.formatMoney(money))
end

local function years(y)
    if y == nil then
        return "-"
    end
    return T("adv_years", F.formatNumber(y, 1))
end

local function moneyColor(value)
    return (value or 0) >= 0 and "good" or "bad"
end

-- short payback = good, long = bad
local function paybackColor(y)
    if y == nil then
        return "faint"
    end
    return F.levelColor(1 - F.clamp((y - 3) / 25, 0, 1))
end

local function percent(rate, decimals)
    if rate == nil then
        return "-"
    end
    return F.formatPercent(rate, decimals or 1)
end

local function cropIcon(m)
    if m ~= nil and m.icon ~= nil then
        return {file = m.icon, cell = "wheat"}
    end
    return "wheat"
end

local function basisText(m)
    if m.basis == "average" then
        return T("adv_basisAverageN", m.basisExtra or 0)
    elseif m.basis == "season" then
        return T("adv_basisSeasonMonth", F.periodName(m.basisExtra or F.now().period))
    end
    return T("adv_basis_best")
end

local function openAction(tabId, rowKey)
    return {text = T("adv_openTab", T("tab_advisor_" .. tabId)), run = function(_, c) c.open("advisor", tabId, rowKey) end}
end

---------------------------------------------------------------------------------------------------------------------
-- margins
---------------------------------------------------------------------------------------------------------------------

local function yieldLine(m)
    local value = T("ui_perHa", F.formatVolumeShort(m.yieldPerHa))
    if m.recorded then
        value = value .. "  ·  " .. T("adv_yieldOwn", F.formatPercent(m.yieldRatio or 1), m.seasons or 0)
    else
        value = value .. "  ·  " .. T("adv_yieldBase")
    end
    return {label = T("adv_yield"), value = value, color = m.recorded and "info" or "text"}
end

function FOViewAdvisor.marginDetail(m)
    if m == nil then
        return nil
    end
    local c = m.costs
    local lines = {}
    local function line(label, value, color, bar, barColor)
        table.insert(lines, {label = label, value = value, color = color, bar = bar, barColor = barColor})
    end
    table.insert(lines, yieldLine(m))
    local priceText = F.formatPrice(m.price) .. "  ·  " .. basisText(m)
    if m.basisWanted ~= nil and m.basisWanted ~= m.basis then
        priceText = priceText .. "  ·  " .. T("adv_basisFallback")
    end
    line(T("adv_price"), priceText)
    line(T("adv_revenue"), perHa(m.revenuePerHa), "accent")
    line(T("adv_costSeed"), m.seedLiters > 0 and (F.formatMoney(c.seed) .. "  ·  " .. F.formatVolume(m.seedLiters)) or T("adv_noSeed"), "dim")
    line(T("adv_costFert"), F.formatMoney(c.fertilizer) .. "  ·  " .. T("adv_passes", m.fertPasses), "dim")
    line(T("adv_costLime"), F.formatMoney(c.lime) .. "  ·  " .. (m.limeShare > 0 and T("adv_limeShare", F.formatPercent(m.limeShare))
        or T("adv_limeNone")), "dim")
    line(T("adv_costHerbicide"), F.formatMoney(c.herbicide) .. "  ·  " .. T("adv_passes", m.weedPasses), "dim")
    line(T("adv_costFuel"), F.formatMoney(c.fuel) .. "  ·  " .. F.formatVolume(m.fuelLiters) .. "  ·  " .. T("adv_fuelFrom_" .. m.fuelSource), "dim")
    line(T("adv_costWage"), m.countWage and (F.formatMoney(c.wage) .. "  ·  " .. perHour(m.wagePerHour)) or T("adv_notCounted"), "dim")
    line(T("adv_costs"), perHa(m.costPerHa), "warn", m.revenuePerHa > 0 and F.clamp(m.costPerHa / m.revenuePerHa, 0, 1) or 1, "warn")
    line(T("adv_margin"), perHa(m.marginPerHa), moneyColor(m.marginPerHa))
    line(T("adv_hours"), T("ui_perHa", F.formatHours(m.hoursPerHa)) .. (m.hoursGuessed and ("  ·  " .. T("adv_hoursGuessed")) or ""))
    line(T("adv_marginHour"), perHour(m.marginPerHour), moneyColor(m.marginPerHour))
    local notes = {T("adv_marginNote")}
    table.insert(notes, m.recorded and T("adv_yieldNoteOwn", m.seasons or 0) or T("adv_yieldNoteBase"))
    if m.skipped then
        table.insert(notes, T("adv_skippedNote"))
    end
    local name = m.crop ~= nil and F.getFillTypeName(m.crop.fillTypeIndex) or nil
    return {
        title = m.title,
        sub = T("adv_marginSub", F.formatMoney(m.marginPerHa)),
        image = m.icon,
        icon = "wheat",
        badge = {text = T("adv_estimate"), color = "info"},
        lines = lines,
        notes = table.concat(notes, " "),
        actions = {
            {text = T("adv_planCrops"), run = function(_, ctx) ctx.open("plan", "suggest") end},
            {text = T("adv_priceAlert"), enabled = name ~= nil, run = function(_, ctx) ctx.open("advisor", "alerts", "good_" .. tostring(name)) end},
            {text = T("module_market"), run = function(_, ctx) ctx.open("market", "prices", m.crop ~= nil and m.crop.fillTypeIndex or nil) end},
        },
    }
end

local function nextBasis(basis)
    for i, b in ipairs(FOAdvisor.BASES) do
        if b == basis then
            return FOAdvisor.BASES[i % #FOAdvisor.BASES + 1]
        end
    end
    return FOAdvisor.BASES[1]
end

local function buildMargins(ctx)
    local state = ctx.state
    state.basis = state.basis or FOAdvisor.defaultBasis()
    local margins = FOAdvisor.getMargins(state.basis)
    local rows = {}
    local bestHour, recorded = nil, 0
    for _, m in ipairs(margins) do
        if m.recorded then
            recorded = recorded + 1
        end
        if not m.skipped and m.marginPerHour ~= nil and (bestHour == nil or m.marginPerHour > bestHour.marginPerHour) then
            bestHour = m
        end
        table.insert(rows, {
            key = m.fruitName,
            icon = cropIcon(m),
            dim = m.skipped,
            cells = {
                crop = m.skipped and {text = m.title .. "  ·  " .. T("adv_leftOut"), color = "dim"} or m.title,
                yield = {text = T("ui_perHa", F.formatVolumeShort(m.yieldPerHa)), color = m.recorded and "info" or "text"},
                price = F.formatPrice(m.price),
                revenue = F.formatMoney(m.revenuePerHa),
                costs = {text = F.formatMoney(m.costPerHa), color = "dim"},
                margin = {text = F.formatMoney(m.marginPerHa), color = moneyColor(m.marginPerHa)},
                perHour = {text = perHour(m.marginPerHour), color = moneyColor(m.marginPerHour)},
                hours = F.formatHours(m.hoursPerHa),
            },
            sort = {crop = F.lower(m.title), yield = m.yieldPerHa, price = m.price, revenue = m.revenuePerHa, costs = m.costPerHa,
                    margin = m.marginPerHa, perHour = m.marginPerHour or -1e9, hours = m.hoursPerHa},
        })
    end
    local best = FOAdvisor.getBestCrops(1, state.basis)[1]
    local fuel = tonumber(FOAdvisor.setting("advFuelPerHour")) or 0
    return {
        kpis = {
            {label = T("adv_kpiBestMargin"), value = best ~= nil and best.title or "-", sub = best ~= nil and perHa(best.marginPerHa) or T("ui_noData"),
             color = "good", icon = "star"},
            {label = T("adv_kpiBestHour"), value = bestHour ~= nil and bestHour.title or "-",
             sub = bestHour ~= nil and perHour(bestHour.marginPerHour) or T("ui_noData"), color = "accent", icon = "clock"},
            {label = T("adv_kpiCrops"), value = tostring(#margins), sub = T("adv_kpiCropsSub", recorded), icon = "wheat",
             progress = #margins > 0 and recorded / #margins or 0},
            {label = T("adv_kpiFuel"), value = fuel > 0 and T("adv_litersPerHour", F.formatNumber(fuel, 0)) or T("adv_fuelAuto"),
             sub = T("adv_kpiFuelSub", F.formatMoney((FOFleet ~= nil and FOFleet.dieselPrice ~= nil and FOFleet.dieselPrice() or 0) * 1000)),
             color = "info", icon = "fuel"},
            {label = T("adv_kpiBasis"), value = T("adv_basis_" .. state.basis), sub = T("adv_kpiBasisSub"), color = "info", icon = "coins"},
        },
        columns = {
            {key = "crop", title = T("adv_colCrop")},
            {key = "yield", title = T("adv_colYield"), w = 105, align = "right"},
            {key = "price", title = T("adv_colPrice"), w = 95, align = "right"},
            {key = "revenue", title = T("adv_colRevenue"), w = 100, align = "right"},
            {key = "costs", title = T("adv_colCosts"), w = 95, align = "right"},
            {key = "margin", title = T("adv_colMargin"), w = 105, align = "right"},
            {key = "perHour", title = T("adv_colPerHour"), w = 100, align = "right"},
            {key = "hours", title = T("adv_colHours"), w = 75, align = "right"},
        },
        rows = rows,
        sort = {key = "margin", desc = true},
        empty = T("adv_noCrops"),
        summary = {title = T("tab_advisor_margins"), icon = "advisor", notes = T("adv_marginNote")},
        detail = function(row) return FOViewAdvisor.marginDetail(FOAdvisor.marginOf(row.key, state.basis)) end,
        tabAction = {text = T("adv_basisButton", T("adv_basis_" .. state.basis)), run = function(c)
            c.state.basis = nextBasis(c.state.basis)
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- land
---------------------------------------------------------------------------------------------------------------------

local function fieldNames(land, max)
    local names = {}
    for i, info in ipairs(land.fields) do
        if i <= (max or 3) then
            table.insert(names, FOFields.displayName(info))
        end
    end
    if #land.fields > (max or 3) then
        table.insert(names, "+" .. (#land.fields - (max or 3)))
    end
    return table.concat(names, ", ")
end

function FOViewAdvisor.landDetail(land)
    if land == nil then
        return nil
    end
    local lines = {}
    local function line(label, value, color, bar, barColor)
        table.insert(lines, {label = label, value = value, color = color, bar = bar, barColor = barColor})
    end
    line(T("adv_landPrice"), F.formatMoney(land.price), "accent")
    line(T("adv_landArea"), F.formatArea(land.areaHa, 2))
    line(T("adv_landFieldArea"), land.fieldHa > 0 and (F.formatArea(land.fieldHa, 2) .. (#land.fields > 0 and ("  ·  " .. fieldNames(land, 3)) or ""))
        or T("adv_noField"), land.fieldHa > 0 and "text" or "warn")
    line(T("adv_landPerHa"), land.perHa ~= nil and perHa(land.perHa) or "-")
    line(T("adv_landPerFieldHa"), land.perFieldHa ~= nil and perHa(land.perFieldHa) or "-")
    if land.crop ~= nil then
        line(T("adv_landCrop"), land.crop.title .. "  ·  " .. perHa(land.crop.marginPerHa), "good")
    end
    if land.potential ~= nil then
        line(T("adv_landPotential"), F.formatPercent(land.potential), land.potential >= 1 and "good" or "warn",
            F.clamp(land.potential / 1.25, 0, 1), "info")
    end
    line(T("adv_landMarginHa"), land.marginPerHa ~= nil and perHa(land.marginPerHa) or "-", moneyColor(land.marginPerHa))
    line(T("adv_landMarginYear"), land.marginPerYear ~= nil and F.formatMoney(land.marginPerYear) or "-", moneyColor(land.marginPerYear))
    line(T("adv_landPayback"), years(land.paybackYears), paybackColor(land.paybackYears))
    line(T("adv_landReturn"), land.returnRate ~= nil and T("adv_perYear", percent(land.returnRate)) or "-", "info")
    if land.distance ~= nil then
        line(T("adv_landDistance"), F.formatDistance(land.distance) .. (land.nearest ~= nil and ("  ·  " .. FOFields.displayName(land.nearest)) or ""))
    end
    local first = land.fields[1]
    local notes = T("adv_landNote")
    if land.potential ~= nil then
        notes = notes .. " " .. T("adv_landNotePf")
    end
    if first == nil then
        notes = notes .. " " .. T("adv_landNoFieldNote")
    end
    return {
        title = land.title,
        sub = T("adv_landSub", F.formatArea(land.areaHa, 1), F.formatMoney(land.price)),
        icon = "field",
        badge = {text = years(land.paybackYears), color = paybackColor(land.paybackYears)},
        lines = lines,
        notes = notes,
        actions = {
            {text = T("ui_showOnMap"), run = function(_, c) c.open("map", "farmlands", first ~= nil and first.id or nil) end},
            {text = T("adv_buyLand"), enabled = first ~= nil, run = function(_, c)
                if first ~= nil then
                    c.open("fields", "farmlands", first.id)
                end
            end},
            {text = T("adv_cropMargins"), run = function(_, c) c.open("advisor", "margins", land.crop ~= nil and land.crop.fruitName or nil) end},
        },
    }
end

local function buildLand(ctx)
    local list = FOAdvisor.getLand()
    local pf = FOPF ~= nil and FOPF.isActive ~= nil and FOPF.isActive()
    local rows = {}
    local cheapest = nil
    for _, land in ipairs(list) do
        if land.perHa ~= nil and (cheapest == nil or land.perHa < cheapest.perHa) then
            cheapest = land
        end
        local cells = {
            land = land.title,
            area = F.formatArea(land.areaHa, 1),
            fields = land.fieldHa > 0 and F.formatArea(land.fieldHa, 1) or {text = "-", color = "faint"},
            price = F.formatMoney(land.price),
            perHa = land.perHa ~= nil and perHa(land.perHa) or "-",
            margin = land.marginPerYear ~= nil and {text = F.formatMoney(land.marginPerYear), color = moneyColor(land.marginPerYear)}
                or {text = "-", color = "faint"},
            payback = {text = years(land.paybackYears), color = paybackColor(land.paybackYears)},
            distance = land.distance ~= nil and F.formatDistance(land.distance) or "-",
        }
        if pf then
            cells.potential = land.potential ~= nil and {value = F.clamp(land.potential / 1.25, 0, 1), text = F.formatPercent(land.potential),
                color = land.potential >= 1 and "good" or "warn"} or {value = 0, text = "-"}
        end
        local crop = land.fields[1] ~= nil and land.fields[1].crop or nil
        table.insert(rows, {
            key = land.farmlandId,
            icon = crop ~= nil and crop.icon ~= nil and {file = crop.icon, cell = "field"} or "field",
            dim = land.paybackYears == nil,
            cells = cells,
            sort = {land = F.lower(land.title), area = land.areaHa, fields = land.fieldHa, price = land.price, perHa = land.perHa or 1e12,
                    margin = land.marginPerYear or -1e12, payback = land.paybackYears or 1e9, distance = land.distance or 1e9,
                    potential = land.potential or 0},
        })
    end
    local columns = {
        {key = "land", title = T("adv_colLand")},
        {key = "area", title = T("adv_colArea"), w = 70, align = "right"},
        {key = "fields", title = T("adv_colFieldArea"), w = 70, align = "right"},
        {key = "price", title = T("adv_colLandPrice"), w = 100, align = "right"},
        {key = "perHa", title = T("adv_colPerHa"), w = 105, align = "right"},
        {key = "margin", title = T("adv_colMarginYear"), w = 100, align = "right"},
        {key = "payback", title = T("adv_colPayback"), w = 90, align = "right"},
        {key = "distance", title = T("adv_colDistance"), w = 75, align = "right"},
    }
    if pf then
        table.insert(columns, {key = "potential", title = T("adv_colPotential"), w = 90, kind = "bar"})
    end
    local best = list[1] ~= nil and list[1].paybackYears ~= nil and list[1] or nil
    local crop = FOAdvisor.getBestCrops(1)[1]
    return {
        kpis = {
            {label = T("adv_kpiForSale"), value = tostring(#list), sub = T("adv_kpiForSaleSub"), color = "accent", icon = "flag"},
            {label = T("adv_kpiBestDeal"), value = best ~= nil and years(best.paybackYears) or "-", sub = best ~= nil and best.title or T("ui_noData"),
             color = best ~= nil and paybackColor(best.paybackYears) or "faint", icon = "star"},
            {label = T("adv_kpiCheapest"), value = cheapest ~= nil and perHa(cheapest.perHa) or "-",
             sub = cheapest ~= nil and cheapest.title or T("ui_noData"), color = "info", icon = "coins"},
            {label = T("adv_kpiLandCrop"), value = crop ~= nil and crop.title or "-", sub = crop ~= nil and perHa(crop.marginPerHa) or T("ui_noData"),
             color = "good", icon = "wheat"},
            {label = T("adv_kpiBalance"), value = F.formatMoney(F.getBalance()), sub = T("adv_kpiBalanceSub"), icon = "coins"},
        },
        columns = columns,
        rows = rows,
        sort = {key = "payback"},
        empty = T("adv_noLand"),
        summary = {title = T("tab_advisor_land"), icon = "field", notes = T("adv_landNote")},
        detail = function(row) return FOViewAdvisor.landDetail(FOAdvisor.landById(row.key)) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- loan
---------------------------------------------------------------------------------------------------------------------

function FOViewAdvisor.adviceText(a)
    if a.advice == "repay" then
        return T("adv_adviceRepay", F.formatMoney(a.repay), F.formatMoney(a.buffer))
    elseif a.advice == "borrow" then
        return T("adv_adviceBorrow", F.formatMoney(a.borrow), F.formatMoney(a.buffer))
    elseif a.advice == "keep" then
        return T("adv_adviceKeep", F.formatMoney(a.buffer))
    elseif a.advice == "tight" then
        return T("adv_adviceTight", F.formatMoney(a.buffer))
    end
    return T("adv_adviceNone")
end

function FOViewAdvisor.adviceShort(a)
    if a.advice == "repay" then
        return T("adv_shortRepay", F.formatMoney(a.repay))
    elseif a.advice == "borrow" then
        return T("adv_shortBorrow", F.formatMoney(a.borrow))
    elseif a.advice == "keep" then
        return T("adv_shortKeep")
    elseif a.advice == "tight" then
        return T("adv_shortTight")
    end
    return T("adv_shortNone")
end

-- the short verdict on borrowing (with spare money: invest it instead of repaying when that returns more)
function FOViewAdvisor.borrowShort(a)
    if a.bestReturn == nil then
        return T("adv_borrowUnknownShort")
    elseif a.advice == "repay" and a.borrowPays then
        return T("adv_orInvest")
    end
    return a.borrowPays and T("adv_borrowPaysShort") or T("adv_borrowNotPaysShort")
end

local function borrowText(a)
    if a.bestReturn == nil then
        return T("adv_borrowUnknown")
    elseif a.borrowPays then
        return T("adv_borrowPays", percent(a.bestReturn), percent(a.rate, 2))
    end
    return T("adv_borrowNotPays", percent(a.bestReturn), percent(a.rate, 2))
end

local function rateSourceText(a)
    if a.rateSource == "measured" then
        return T("adv_rateMeasured", a.rateDays or 0)
    elseif a.rateSource == "els" then
        return T("adv_rateEls")
    end
    return T("adv_rateAssumed")
end

local function gameFinancesAction()
    return {text = T("adv_financesPage"), enabled = FOEconomy ~= nil and FOEconomy.canOpenGameFinances ~= nil and FOEconomy.canOpenGameFinances(),
            run = function(_, c) return FOEconomy.openGameFinances(c) end}
end

-- the forecast's balance per month, the lowest one marked
local function forecastChart(a)
    local f = a.forecast
    if f == nil or f.months == nil then
        return nil
    end
    local bars = {}
    for i, month in ipairs(f.months) do
        if i <= 12 then
            local low = a.lowestIndex == i
            table.insert(bars, {value = math.max(month.balance or 0, 0), label = F.periodName(month.period, true),
                                color = low and "warn" or ((month.balance or 0) >= a.buffer and "info" or "bad")})
        end
    end
    return {title = T("adv_chartForecast"), bars = bars}
end

-- the loan tab's rows: {key, label, value, color, note, help}
local function loanRows(a)
    local list = {}
    local function add(key, label, value, color, note, help)
        table.insert(list, {key = key, label = label, value = value, color = color, note = note, help = help})
    end
    local loanNote = a.elsActive and T("adv_loanEls") or (a.max ~= nil and T("adv_loanOfMax", F.formatMoney(a.max)) or "")
    add("loan", T("adv_rowLoan"), F.formatMoney(a.loan), a.loan > 0 and "warn" or "good", loanNote, "adv_helpLoan")
    add("rate", T("adv_rowRate"), T("adv_perYear", percent(a.rate, 2)), a.rateSource == "assumed" and "dim" or "text", rateSourceText(a), "adv_helpRate")
    add("perDay", T("adv_rowPerDay"), F.formatMoney(a.perDay), a.perDay > 0.5 and "bad" or "faint", T("adv_perDayNote", a.daysPerYear), "adv_helpInterest")
    add("perMonth", T("adv_rowPerMonth"), F.formatMoney(a.perMonth), a.perMonth > 0.5 and "bad" or "faint", "", "adv_helpInterest")
    add("perYear", T("adv_rowPerYear"), F.formatMoney(a.perYear), a.perYear > 0.5 and "bad" or "faint", "", "adv_helpInterest")
    add("available", T("adv_rowAvailable"), a.available ~= nil and F.formatMoney(a.available) or "-", "good",
        a.elsActive and T("adv_loanEls") or (a.available == nil and T("ui_unknown") or ""), "adv_helpAvailable")
    add("balance", T("adv_rowBalance"), F.formatMoney(a.balance), "text", "", "adv_helpForecast")
    local lowMonth = a.lowestIndex ~= nil and a.forecast ~= nil and a.forecast.months[a.lowestIndex] or nil
    add("lowest", T("adv_rowLowest"), F.formatMoney(a.lowest), a.lowest >= a.buffer and "info" or "bad",
        lowMonth ~= nil and F.periodName(lowMonth.period) or T("adv_lowestNow"), "adv_helpForecast")
    add("buffer", T("adv_rowBuffer"), F.formatMoney(a.buffer), "dim",
        T("adv_bufferNote", F.formatNumber(a.safetyMonths, a.safetyMonths % 1 == 0 and 0 or 1), F.formatMoney(a.monthlyCosts)), "adv_helpBuffer")
    if a.advice == "borrow" or a.advice == "tight" then
        add("repay", T("adv_rowShortfall"), F.formatMoney(a.shortfall or 0), "bad", T("adv_shortfallNote"), "adv_helpBuffer")
    else
        add("repay", T("adv_rowRepay"), F.formatMoney(a.repay), a.repay > 0 and "good" or "faint",
            a.repay > 0 and T("adv_repayNote", F.formatMoney(FOAdvisor.LOAN_STEP)) or "", "adv_helpBuffer")
    end
    add("landReturn", T("adv_rowLandReturn"), a.landReturn ~= nil and T("adv_perYear", percent(a.landReturn)) or "-", "info",
        a.land ~= nil and a.land.title or T("adv_noLandShort"), "adv_helpReturn")
    add("cropReturn", T("adv_rowCropReturn"), a.cropReturn ~= nil and T("adv_perSeason", percent(a.cropReturn)) or "-", "info",
        a.crop ~= nil and a.crop.title or "-", "adv_helpReturn")
    add("advice", T("adv_rowAdvice"), FOViewAdvisor.adviceShort(a), (a.advice == "borrow" or a.advice == "tight") and "warn" or "accent", FOViewAdvisor.borrowShort(a), nil)
    return list
end

function FOViewAdvisor.loanDetail(a, row)
    local lines = {
        {label = T("adv_rowLoan"), value = F.formatMoney(a.loan), color = a.loan > 0 and "warn" or "good",
         bar = (a.max ~= nil and a.max > 0) and F.clamp(a.gameLoan / a.max, 0, 1) or nil, barColor = "warn"},
        {label = T("adv_rowRate"), value = T("adv_perYear", percent(a.rate, 2))},
        {label = T("adv_rateFrom"), value = rateSourceText(a), color = a.rateSource == "assumed" and "warn" or "dim"},
        {label = T("adv_rowPerMonth"), value = F.formatMoney(a.perMonth), color = "bad"},
        {label = T("adv_rowAvailable"), value = a.available ~= nil and F.formatMoney(a.available) or "-", color = "good"},
        {label = T("adv_rowLowest"), value = F.formatMoney(a.lowest), color = a.lowest >= a.buffer and "info" or "bad"},
        {label = T("adv_rowBuffer"), value = F.formatMoney(a.buffer)},
        {label = T("adv_rowAdvice"), value = FOViewAdvisor.adviceShort(a), color = "accent"},
    }
    local notes = FOViewAdvisor.adviceText(a) .. " " .. borrowText(a)
    if row ~= nil and row.help ~= nil and row.key ~= "advice" then
        notes = T(row.help)
    end
    return {
        title = row ~= nil and row.label or T("tab_advisor_loan"),
        sub = row ~= nil and (row.value .. ((row.note ~= nil and row.note ~= "") and ("  ·  " .. row.note) or "")) or FOViewAdvisor.adviceShort(a),
        icon = "lock",
        badge = {text = T("adv_estimate"), color = "info"},
        lines = lines,
        notes = notes,
        chart = (row == nil or row.key == "lowest" or row.key == "balance" or row.key == "buffer") and forecastChart(a) or nil,
        actions = {
            gameFinancesAction(),
            {text = T("adv_economyLoan"), run = function(_, c) c.open("economy", "loan") end},
            {text = T("tab_advisor_land"), run = function(_, c) c.open("advisor", "land") end},
        },
    }
end

local function buildLoan(ctx)
    local a = FOAdvisor.getLoanAdvice()
    local list = loanRows(a)
    local rows = {}
    for i, r in ipairs(list) do
        table.insert(rows, {key = r.key, icon = r.key == "advice" and "advisor" or "coins",
            cells = {item = r.label, value = {text = r.value, color = r.color}, note = {text = r.note or "", color = "dim"}},
            sort = {item = i}})
    end
    local byKey = {}
    for _, r in ipairs(list) do
        byKey[r.key] = r
    end
    return {
        kpis = {
            {label = T("adv_kpiLoan"), value = F.formatMoney(a.loan), sub = a.max ~= nil and T("adv_loanOfMax", F.formatMoney(a.max)) or T("adv_kpiLoanSub"),
             color = a.loan > 0 and "warn" or "good", icon = "lock",
             progress = (a.max ~= nil and a.max > 0) and F.clamp(a.gameLoan / a.max, 0, 1) or nil},
            {label = T("adv_kpiRate"), value = percent(a.rate, 2), sub = rateSourceText(a), color = a.rateSource == "assumed" and "faint" or "info",
             icon = "info"},
            {label = T("adv_kpiInterestMonth"), value = F.formatMoney(a.perMonth), sub = T("adv_kpiInterestMonthSub", F.formatMoney(a.perDay)),
             color = a.perMonth > 0.5 and "bad" or "faint", icon = "down"},
            {label = T("adv_kpiAvailable"), value = a.available ~= nil and F.formatMoney(a.available) or "-", sub = T("adv_kpiAvailableSub"),
             color = "good", icon = "coins"},
            {label = T("adv_kpiAdvice"), value = FOViewAdvisor.adviceShort(a), sub = FOViewAdvisor.borrowShort(a),
             color = (a.advice == "borrow" or a.advice == "tight") and "warn" or "accent", icon = "advisor"},
        },
        columns = {
            {key = "item", title = T("adv_colItem")},
            {key = "value", title = T("adv_colValue"), w = 190, align = "right"},
            {key = "note", title = T("adv_colNote"), w = 380},
        },
        rows = rows,
        sort = {key = "item"},
        summary = FOViewAdvisor.loanDetail(a),
        detail = function(row) return FOViewAdvisor.loanDetail(a, byKey[row.key]) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- alerts
---------------------------------------------------------------------------------------------------------------------

local function directionBadge(above)
    if above then
        return {text = T("adv_above"), color = "good"}
    end
    return {text = T("adv_below"), color = "info"}
end

local function stateBadge(a)
    if a.price == nil then
        return {text = T("adv_noBuyer"), color = "faint"}
    elseif a.reached then
        return {text = T("adv_reached"), color = "good"}
    end
    local share = a.target > 0 and math.abs(a.gap or 0) / a.target or 0
    return {text = T("adv_toGo", F.formatPercent(share)), color = "info"}
end

local function lastText(a)
    if a.lastDay == nil then
        return T("adv_never")
    end
    local days = F.now().monotonicDay - a.lastDay
    if days <= 0 then
        return T("adv_today")
    end
    return T("adv_daysAgo", days)
end

local function askAmount(ctx, prompt, default, fn)
    ctx.askText(prompt, tostring(math.floor((default or 0) + 0.5)), function(text)
        local value = FOAdvisor.parseAmount(text)
        if value == nil or value <= 0 or value >= FOAdvisor.MAX_TARGET then
            ctx.toast(T("adv_badAmount"), "bad")
            return false
        end
        return fn(value)
    end)
    return false
end

function FOViewAdvisor.alertDetail(a)
    if a == nil then
        return nil
    end
    local lines = {
        {label = T("adv_colGood"), value = a.title},
        {label = T("adv_direction"), value = a.above and T("adv_whenAbove") or T("adv_whenBelow"), color = directionBadge(a.above).color},
        {label = T("adv_target"), value = F.formatMoney(a.target), color = "accent"},
        {label = T("adv_bestNow"), value = a.price ~= nil and F.formatMoney(a.price) or T("adv_noBuyer"), color = a.reached and "good" or "text",
         bar = a.progress, barColor = a.reached and "good" or "info"},
        {label = T("adv_where"), value = a.station or "-"},
        {label = T("adv_gap"), value = a.gap ~= nil and F.formatSignedMoney(a.gap) or "-", color = a.reached and "good" or "dim"},
        {label = T("adv_lastFired"), value = lastText(a) .. (a.lastPrice ~= nil and ("  ·  " .. F.formatMoney(a.lastPrice)) or "")},
        {label = T("adv_setBy"), value = a.by ~= nil and tostring(a.by) or "-", color = "dim"},
    }
    return {
        title = a.title,
        sub = T(a.above and "adv_alertSubAbove" or "adv_alertSubBelow", F.formatMoney(a.target)),
        image = a.icon,
        icon = "bell",
        badge = stateBadge(a),
        lines = lines,
        notes = T("adv_alertNote"),
        actions = {
            {text = T("adv_changeTarget"), run = function(_, c)
                return askAmount(c, T("adv_askTarget", a.title), a.target, function(value)
                    if not FOAdvisor.changeAlert(a, {target = value}) then
                        c.toast(T("ui_notAllowed"), "bad")
                    end
                    return true
                end)
            end},
            {text = a.above and T("adv_makeBelow") or T("adv_makeAbove"), run = function(_, c)
                if not FOAdvisor.changeAlert(a, {above = not a.above}) then
                    c.toast(T("ui_notAllowed"), "bad")
                end
                return true
            end},
            {text = T("adv_delete"), run = function(_, c)
                c.confirm(T("adv_confirmDelete", a.title), function()
                    if not FOAdvisor.removeAlert(a) then
                        c.toast(T("ui_notAllowed"), "bad")
                    end
                    return true
                end)
                return false
            end},
        },
    }
end

local function goodDetail(g)
    if g == nil then
        return nil
    end
    local count = 0
    for _, a in ipairs(FOAdvisor.getAlerts()) do
        if a.good == g.good then
            count = count + 1
        end
    end
    local lines = {
        {label = T("adv_bestNow"), value = F.formatMoney(g.price), color = "accent"},
        {label = T("adv_where"), value = g.station},
        {label = T("adv_alertsForGood"), value = tostring(count), color = count > 0 and "info" or "faint"},
    }
    local stats = FOMarket ~= nil and FOMarket.getHistoryStats ~= nil and FOMarket.getHistoryStats(g.fillTypeIndex) or nil
    if stats ~= nil then
        table.insert(lines, {label = T("adv_recorded", stats.n), value = F.formatPrice(stats.min) .. "  –  " .. F.formatPrice(stats.max), color = "info"})
    end
    local function add(above)
        return function(_, c)
            local default = g.price * (above and 1.1 or 0.9)
            return askAmount(c, T(above and "adv_askTargetAbove" or "adv_askTargetBelow", g.title), default, function(value)
                if FOAdvisor.addAlert(g.good, value, above) then
                    c.toast(T("adv_added", g.title), "good")
                    c.state.mode = "alerts"
                    c.state.selectedKey = nil
                else
                    c.toast(T("adv_addRefused"), "bad")
                end
                return true
            end)
        end
    end
    return {
        title = g.title,
        sub = T("adv_pickSub"),
        image = g.icon,
        icon = "market",
        badge = {text = F.formatMoney(g.price), color = "accent"},
        lines = lines,
        notes = T("adv_pickNote"),
        actions = {
            {text = T("adv_addAbove"), run = add(true)},
            {text = T("adv_addBelow"), run = add(false)},
            {text = T("module_market"), run = function(_, c) c.open("market", "prices", g.fillTypeIndex) end},
        },
    }
end

local function buildPick(ctx)
    local goods = FOAdvisor.getGoods()
    local byKey = {}
    local counts = {}
    for _, a in ipairs(FOAdvisor.getAlerts()) do
        counts[a.good] = (counts[a.good] or 0) + 1
    end
    local rows = {}
    for _, g in ipairs(goods) do
        byKey[g.key] = g
        table.insert(rows, {
            key = g.key,
            icon = g.icon ~= nil and {file = g.icon, cell = "market"} or "market",
            cells = {good = g.title, price = {text = F.formatMoney(g.price), color = "accent"}, station = g.station,
                     alerts = counts[g.good] ~= nil and tostring(counts[g.good]) or {text = "-", color = "faint"}},
            sort = {good = F.lower(g.title), price = g.price, station = F.lower(g.station), alerts = counts[g.good] or 0},
        })
    end
    return {
        live = false,
        kpis = {
            {label = T("adv_kpiPick"), value = tostring(#goods), sub = T("adv_kpiPickSub"), color = "accent", icon = "market"},
            {label = T("adv_kpiAlerts"), value = tostring(#FOAdvisor.getAlerts()), sub = T("adv_kpiAlertsMax", FOAdvisor.MAX_ALERTS), icon = "bell"},
            {label = T("adv_kpiHowPick"), value = T("adv_kpiHowPickValue"), sub = T("adv_kpiHowPickSub"), color = "info", icon = "info"},
        },
        columns = {
            {key = "good", title = T("adv_colGood")},
            {key = "price", title = T("adv_colBestNow"), w = 150, align = "right"},
            {key = "station", title = T("adv_colWhere"), w = 260},
            {key = "alerts", title = T("adv_colAlerts"), w = 100, align = "right"},
        },
        rows = rows,
        sort = {key = "good"},
        empty = T("adv_noGoods"),
        detail = function(row) return goodDetail(byKey[row.key]) end,
        tabAction = {text = T("adv_backToAlerts"), run = function(c)
            c.state.mode = "alerts"
            c.state.selectedKey = nil
            return true
        end},
    }
end

local function buildAlerts(ctx)
    local state = ctx.state
    if type(state.selectedKey) == "string" and string.sub(state.selectedKey, 1, 5) == "good_" then
        state.mode = "add"
    end
    if state.mode == "add" then
        return buildPick(ctx)
    end
    local alerts = FOAdvisor.getAlerts()
    local rows = {}
    local reached = 0
    for _, a in ipairs(alerts) do
        if a.reached then
            reached = reached + 1
        end
        table.insert(rows, {
            key = a.key,
            icon = a.icon ~= nil and {file = a.icon, cell = "bell"} or "bell",
            cells = {
                good = a.title,
                direction = directionBadge(a.above),
                target = {text = F.formatMoney(a.target), color = "accent"},
                price = a.price ~= nil and F.formatMoney(a.price) or {text = "-", color = "faint"},
                station = a.station or "-",
                gap = a.gap ~= nil and {text = F.formatSignedMoney(a.gap), color = a.reached and "good" or "dim"} or "-",
                state = stateBadge(a),
                last = {text = lastText(a), color = a.lastDay ~= nil and "text" or "faint"},
            },
            sort = {good = F.lower(a.title), direction = a.above and 1 or 0, target = a.target, price = a.price or -1, station = a.station or "",
                    gap = a.gap or -1e9, state = a.reached and 0 or 1, last = -(a.lastDay or -1)},
        })
    end
    return {
        live = false,
        kpis = {
            {label = T("adv_kpiAlerts"), value = tostring(#alerts), sub = T("adv_kpiAlertsMax", FOAdvisor.MAX_ALERTS), icon = "bell"},
            {label = T("adv_kpiReached"), value = tostring(reached), sub = T("adv_kpiReachedSub"), color = reached > 0 and "good" or "faint",
             icon = "check", progress = #alerts > 0 and reached / #alerts or 0},
            {label = T("adv_kpiNotify"), value = FOAdvisor.setting("notifyPriceAlerts") ~= false and T("ui_on") or T("ui_off"),
             sub = T("adv_kpiNotifySub"), color = "info", icon = "info"},
        },
        columns = {
            {key = "good", title = T("adv_colGood")},
            {key = "direction", title = T("adv_colDirection"), w = 95, kind = "badge"},
            {key = "target", title = T("adv_colTarget"), w = 100, align = "right"},
            {key = "price", title = T("adv_colBestNow"), w = 100, align = "right"},
            {key = "station", title = T("adv_colWhere"), w = 150},
            {key = "gap", title = T("adv_colGap"), w = 95, align = "right"},
            {key = "state", title = T("adv_colState"), w = 110, kind = "badge"},
            {key = "last", title = T("adv_colLast"), w = 90, align = "right"},
        },
        rows = rows,
        sort = {key = "state"},
        empty = T("adv_noAlerts"),
        summary = {title = T("tab_advisor_alerts"), icon = "bell", notes = T("adv_alertsHelp"),
                   actions = {{text = T("adv_addAlert"), run = function(_, c)
                       c.state.mode = "add"
                       c.state.selectedKey = nil
                       return true
                   end}}},
        detail = function(row) return FOViewAdvisor.alertDetail(FOAdvisor.alertByKey(row.key)) end,
        tabAction = {text = T("adv_addAlert"), run = function(c)
            c.state.mode = "add"
            c.state.selectedKey = nil
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- overview
---------------------------------------------------------------------------------------------------------------------

-- a detail of another tab with "Open <tab>" as its first action
local function withOpen(detail, tabId, rowKey)
    if detail == nil then
        return nil
    end
    local actions = {openAction(tabId, rowKey)}
    for _, action in ipairs(detail.actions or {}) do
        if #actions < 3 then
            table.insert(actions, action)
        end
    end
    detail.actions = actions
    return detail
end

local function buildOverview(ctx)
    local rows = {}
    local open = {}
    local function add(row, tabId, rowKey, detail)
        table.insert(rows, row)
        open[row.key] = {tab = tabId, rowKey = rowKey, detail = detail}
    end
    local crops = FOAdvisor.getBestCrops(3)
    for i, m in ipairs(crops) do
        add({key = "crop_" .. m.fruitName, icon = cropIcon(m),
             cells = {kind = {text = T("adv_kindCrop", i), color = "good"}, item = m.title,
                      value = {text = perHa(m.marginPerHa), color = moneyColor(m.marginPerHa)},
                      note = {text = T("adv_noteCrop", m.marginPerHour ~= nil and F.formatMoney(m.marginPerHour) or "-", basisText(m)), color = "dim"}},
             sort = {kind = i}}, "margins", m.fruitName, function() return FOViewAdvisor.marginDetail(m) end)
    end
    local land = FOAdvisor.getLand()[1]
    if land ~= nil and land.paybackYears ~= nil then
        add({key = "land", icon = "field",
             cells = {kind = {text = T("adv_kindLand"), color = "accent"}, item = land.title .. "  ·  " .. F.formatArea(land.fieldHa, 1),
                      value = F.formatMoney(land.price),
                      note = {text = T("adv_notePayback", years(land.paybackYears), F.formatMoney(land.marginPerYear or 0)), color = "dim"}},
             sort = {kind = 10}}, "land", land.farmlandId, function() return FOViewAdvisor.landDetail(land) end)
    else
        add({key = "land", icon = "field", dim = true,
             cells = {kind = {text = T("adv_kindLand"), color = "faint"},
                      item = {text = land == nil and T("adv_noLandShort") or T("adv_noLandPayback"), color = "faint"}, value = "-",
                      note = ""}, sort = {kind = 10}}, "land", nil, nil)
    end
    local a = FOAdvisor.getLoanAdvice()
    add({key = "loan", icon = "lock",
         cells = {kind = {text = T("adv_kindLoan"), color = "info"}, item = FOViewAdvisor.adviceShort(a),
                  value = {text = F.formatMoney(a.loan), color = a.loan > 0 and "warn" or "good"},
                  note = {text = T("adv_noteLoan", percent(a.rate, 2), F.formatMoney(a.perMonth)), color = "dim"}},
         sort = {kind = 20}}, "loan", "advice", function() return FOViewAdvisor.loanDetail(a) end)
    local alerts = FOAdvisor.getAlerts()
    local reached = 0
    for _, al in ipairs(alerts) do
        if al.reached then
            reached = reached + 1
            add({key = "alert_" .. al.key, icon = al.icon ~= nil and {file = al.icon, cell = "bell"} or "bell",
                 cells = {kind = {text = T("adv_kindAlert"), color = "warn"}, item = al.title,
                          value = {text = F.formatMoney(al.price or 0), color = "good"},
                          note = {text = T(al.above and "adv_alertSubAbove" or "adv_alertSubBelow", F.formatMoney(al.target)) .. "  ·  "
                              .. tostring(al.station or "-"), color = "dim"}},
                 sort = {kind = 30 + reached}}, "alerts", al.key, function() return FOViewAdvisor.alertDetail(al) end)
        end
    end
    if reached == 0 then
        add({key = "alerts", icon = "bell", dim = true,
             cells = {kind = {text = T("adv_kindAlert"), color = "faint"}, item = {text = T("adv_noneReached", #alerts), color = "faint"},
                      value = "-", note = ""}, sort = {kind = 30}}, "alerts", nil, nil)
    end
    local best = crops[1]
    return {
        kpis = {
            {label = T("adv_kpiBestMargin"), value = best ~= nil and best.title or "-", sub = best ~= nil and perHa(best.marginPerHa) or T("ui_noData"),
             color = "good", icon = "star"},
            {label = T("adv_kpiBestDeal"), value = (land ~= nil and land.paybackYears ~= nil) and years(land.paybackYears) or "-",
             sub = land ~= nil and land.title or T("adv_noLandShort"), color = land ~= nil and paybackColor(land.paybackYears) or "faint", icon = "field"},
            {label = T("adv_kpiAdvice"), value = FOViewAdvisor.adviceShort(a), sub = T("adv_kpiRateSub", percent(a.rate, 2)),
             color = (a.advice == "borrow" or a.advice == "tight") and "warn" or "accent", icon = "lock"},
            {label = T("adv_kpiReached"), value = string.format("%d / %d", reached, #alerts), sub = T("adv_kpiReachedSub"),
             color = reached > 0 and "good" or "faint", icon = "bell", progress = #alerts > 0 and reached / #alerts or 0},
            {label = T("adv_kpiBasis"), value = T("adv_basis_" .. FOAdvisor.defaultBasis()), sub = T("adv_kpiEstimates"), color = "info", icon = "info"},
        },
        columns = {
            {key = "kind", title = T("adv_colKind"), w = 150, kind = "badge"},
            {key = "item", title = T("adv_colItem")},
            {key = "value", title = T("adv_colValue"), w = 150, align = "right"},
            {key = "note", title = T("adv_colNote"), w = 330},
        },
        rows = rows,
        sort = {key = "kind"},
        summary = {title = T("tab_advisor_overview"), icon = "advisor", notes = T("adv_overviewNote")},
        detail = function(row)
            local o = open[row.key]
            if o == nil then
                return nil
            end
            if o.detail == nil then
                return {title = T("tab_advisor_" .. o.tab), icon = "advisor", notes = T("adv_overviewNote"), actions = {openAction(o.tab, o.rowKey)}}
            end
            return withOpen(o.detail(), o.tab, o.rowKey)
        end,
    }
end

FarmOps.registerModule({
    id = "advisor",
    tabs = {
        {id = "overview", build = buildOverview},
        {id = "margins", build = buildMargins},
        {id = "land", build = buildLand},
        {id = "loan", build = buildLoan},
        {id = "alerts", build = buildAlerts},
    },
})
