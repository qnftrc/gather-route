local addonName, HR = ...

-- Port of the planner HTML: nearest neighbour, then a windowed segment
-- reversal (2-opt style). Points are tables {x=, y=} in percent.
-- `tick` is called regularly so a caller can yield from a coroutine.
local M = {}
HR.Math = M

local sqrt = math.sqrt

local function distance(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return sqrt(dx * dx + dy * dy)
end
M.distance = distance

local function edge(a, b, cost)
    local d = distance(a, b)
    if cost and cost > 0 and a.cat and b.cat and a.cat ~= b.cat then d = d + cost end
    return d
end

function M.switches(route)
    local n = 0
    for i = 2, #route do
        if route[i].cat and route[i - 1].cat and route[i].cat ~= route[i - 1].cat then n = n + 1 end
    end
    return n
end

function M.nearest(points, start, tick, cost)
    local n = #points
    local used, route = {}, {}
    local cur = start
    for k = 1, n do
        local best, d = nil, math.huge
        for i = 1, n do
            if not used[i] then
                local dd = edge(cur, points[i], cost)
                if dd < d then d, best = dd, i end
            end
        end
        used[best] = true
        route[k] = points[best]
        cur = points[best]
        if tick and k % 50 == 0 then tick() end
    end
    return route
end

function M.improve(route, start, tick, cost)
    local n = #route
    if n < 3 then return route end
    local maxPass = n > 1800 and 1 or (n > 700 and 2 or 5)
    local window = n > 700 and 60 or math.min(n, 220)
    for _ = 1, maxPass do
        local changed = false
        for i = 1, n - 1 do
            local before = i == 1 and start or route[i - 1]
            local jmax = math.min(n, i + window - 1)
            for j = i + 1, jmax do
                local after = j < n and route[j + 1] or nil
                local old = edge(before, route[i], cost) + (after and edge(route[j], after, cost) or 0)
                local new = edge(before, route[j], cost) + (after and edge(route[i], after, cost) or 0)
                if new + 1e-9 < old then
                    local a, b = i, j
                    while a < b do
                        route[a], route[b] = route[b], route[a]
                        a, b = a + 1, b - 1
                    end
                    changed = true
                end
            end
            if tick and i % 20 == 0 then tick() end
        end
        if not changed then break end
    end
    return route
end

function M.pathLength(route, start)
    local sum, cur = 0, start
    for _, p in ipairs(route) do
        sum = sum + distance(cur, p)
        cur = p
    end
    return sum
end

function M.solve(points, start, tick, cost)
    return M.improve(M.nearest(points, start, tick, cost), start, tick, cost)
end
