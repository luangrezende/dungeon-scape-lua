-- title:  Dungeon Scape
-- author: Luan Gomes
-- desc:   Five dungeon levels: grab the key, open the door, reach the exit
-- script: lua

-- Source of truth for the cartridge code.
-- Run `python tools/build.py` to pack it into game.tic and index.html.

---------------------------------------------------------------- constants

local SPR_KEY, SPR_DOOR, SPR_TITLE, SPR_HEART = 364, 366, 368, 428
local SFX_KEY, SFX_DOOR = 0, 1

local PLAYER_SPEED = 1
local ANIM_SPEED = 0.1
local MAX_HEARTS = 3
local START_LEVEL = 1

-- palette indexes (Sweetie 16)
local C_DARK, C_PLUM, C_RED, C_ORANGE, C_GREY, C_GREEN, C_YELLOW, C_WHITE =
  0, 1, 6, 9, 10, 11, 14, 15

-- facing order matches the sprite sheet: up, down, left, right
local UP, DOWN, LEFT, RIGHT = 1, 2, 3, 4
local STEPS = { { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } }
local PLAYER_FRAMES = { { 256, 258 }, { 260, 262 }, { 264, 266 }, { 268, 270 } }
local ENEMY_FRAMES = { { 288, 290 }, { 292, 294 }, { 296, 298 }, { 300, 302 } }

-- sword swing: three frames per direction, drawn next to the player,
-- plus the area it hits ({left, right, top, bottom} relative to the player)
local SWORD = {
  [UP] = { frames = { 322, 324, 326 }, dx = -8, dy = -20, hit = { -9, 8, -22, -4 } },
  [DOWN] = { frames = { 330, 332, 334 }, dx = -8, dy = 6, hit = { -9, 8, 3, 21 } },
  [LEFT] = { frames = { 334, 320, 322 }, dx = -18, dy = -4, hit = { -21, -4, -7, 10 } },
  [RIGHT] = { frames = { 326, 328, 330 }, dx = 2, dy = -4, hit = { 3, 20, -7, 10 } },
}
local SWING_FRAMES = 12
local SWING_COOLDOWN = 8
local GOBLIN_HP = 3
local STUN_FRAMES = 36
local KNOCKBACK = 14       -- pixels pushed back per hit

local EXIT_Y = 24          -- bottom edge of the doorway drawn in the top wall
local SPIKE_PERIOD = 120   -- frames per spike cycle
local SPIKE_UP = 40        -- spikes are out for the first 40 frames...
local SPIKE_WARN = 100     -- ...and start poking out again from frame 100
local DARK_RADIUS = 40

---------------------------------------------------------------- map builder
-- Level 1 was drawn in the TIC-80 map editor. The other levels are built
-- at startup from the same wall tiles, each in its own 30x17 map screen.

local function put(ox, c, r, id) mset(ox + c, r, id) end

local function put2x2(ox, c, r, id)
  put(ox, c, r, id); put(ox, c + 1, r, id + 1)
  put(ox, c, r + 1, id + 16); put(ox, c + 1, r + 1, id + 17)
end

-- full-height room with 2-tile walls, from column c0 to c1
local function room(ox, c0, c1)
  for r = 0, 16 do
    for c = c0, c1 do put(ox, c, r, 0) end
  end
  for c = c0 + 2, c1 - 2 do
    local odd = (c - c0) % 2
    put(ox, c, 0, 130 + odd); put(ox, c, 1, 146 + odd)
    put(ox, c, 15, 194 + odd); put(ox, c, 16, 210 + odd)
  end
  for r = 2, 14 do
    local row = r % 2 == 0 and 0 or 16
    put(ox, c0, r, 160 + row); put(ox, c0 + 1, r, 161 + row)
    put(ox, c1 - 1, r, 164 + row); put(ox, c1, r, 165 + row)
  end
  put2x2(ox, c0, 0, 128); put2x2(ox, c1 - 1, 0, 132)
  put2x2(ox, c0, 15, 192); put2x2(ox, c1 - 1, 15, 196)
end

-- two-row passage through the double wall that starts at column c
local function corridor(ox, c, r)
  for i = 0, 3 do
    put(ox, c + i, r - 2, 166 + i); put(ox, c + i, r - 1, 182 + i)
    put(ox, c + i, r, 0); put(ox, c + i, r + 1, 0)
    put(ox, c + i, r + 2, 134 + i); put(ox, c + i, r + 3, 150 + i)
  end
end

local function pillar(ox, c, r) put2x2(ox, c, r, 198) end

local function block(ox, c, r)
  for i = 0, 3 do
    for j = 0, 3 do put(ox, c + i, r + j, 134 + i + j * 16) end
  end
end

local function exitDoor(ox, c)
  for i = 0, 3 do
    put(ox, c + i, 0, 138 + i); put(ox, c + i, 1, 154 + i); put(ox, c + i, 2, 170 + i)
  end
end

---------------------------------------------------------------- levels
-- Positions are pixels (centre of a 16x16 sprite); spikes are {col, row,
-- phase offset}; exit is the first map column of the doorway.
-- Goblins wake on "door" (first door opened), "key" (first key taken)
-- or after a number of frames.

local function spikeRow(row, c0, c1, step)
  local list = {}
  for c = c0, c1, 2 do
    list[#list + 1] = { c, row, (c - c0) // 2 * step }
  end
  return list
end

local function concat(a, b)
  local out = {}
  for _, v in ipairs(a) do out[#out + 1] = v end
  for _, v in ipairs(b) do out[#out + 1] = v end
  return out
end

local LEVELS = {
  {
    name = "The Cell", hint = "Grab the key, open the door",
    exit = 20, player = { 70, 100 },
    keys = { { 24, 24 } }, doors = { { 128, 64 } },
    goblins = { { 208, 112, wake = "door", speed = 0.6 } },
  },
  {
    name = "Spike Hall", hint = "Time your steps",
    build = function(ox)
      room(ox, 0, 11); room(ox, 12, 29)
      corridor(ox, 10, 7); exitDoor(ox, 20)
      pillar(ox, 17, 11); pillar(ox, 24, 8)
    end,
    exit = 20, player = { 40, 108 },
    keys = { { 64, 24 } }, doors = { { 96, 64 } },
    goblins = {
      { 200, 104, wake = "door", speed = 0.6 },
      { 168, 72, wake = "door", speed = 0.5 },
    },
    spikes = concat(concat(spikeRow(4, 2, 8, 12), spikeRow(10, 2, 8, -12)),
      spikeRow(4, 14, 26, 10)),
  },
  {
    name = "Goblin Pack", hint = "Three of them. Use the sword",
    build = function(ox)
      room(ox, 0, 19); room(ox, 20, 29)
      corridor(ox, 18, 11); exitDoor(ox, 22)
      block(ox, 5, 5); block(ox, 11, 8)
    end,
    exit = 22, player = { 24, 108 },
    keys = { { 136, 24 } }, doors = { { 160, 96 } },
    goblins = {
      { 40, 28, wake = 90, speed = 0.55 },
      { 120, 108, wake = 90, speed = 0.55 },
      { 100, 40, wake = 150, speed = 0.5 },
    },
  },
  {
    name = "Lights Out", hint = "Find the key in the dark",
    build = function(ox)
      room(ox, 0, 13); room(ox, 14, 29)
      corridor(ox, 12, 5); corridor(ox, 12, 11); exitDoor(ox, 4)
      pillar(ox, 6, 9); pillar(ox, 19, 4); pillar(ox, 23, 8); pillar(ox, 19, 11)
    end,
    exit = 4, player = { 28, 108 },
    keys = { { 216, 108 } }, doors = { { 112, 48 } },
    goblins = {
      { 208, 32, wake = "key", speed = 0.65 },
      { 80, 30, wake = 300, speed = 0.5 },
    },
    spikes = { { 12, 11, 0 }, { 14, 11, 0 } },
    dark = true,
  },
  {
    name = "The Goblin King", hint = "Dodge his charge, then strike",
    build = function(ox)
      room(ox, 0, 29); exitDoor(ox, 13)
      pillar(ox, 6, 5); pillar(ox, 22, 5); pillar(ox, 6, 10); pillar(ox, 22, 10)
    end,
    exit = 13, player = { 120, 108 },
    keys = {}, doors = {}, goblins = {},
    boss = { 120, 56 },
    minions = { { 32, 64 }, { 208, 64 } },
  },
}

local function mapOffset(n) return (n - 1) * 30 end

for n, lv in ipairs(LEVELS) do
  if lv.build then lv.build(mapOffset(n)) end
end

---------------------------------------------------------------- state

local state       -- intro | banner | play | hurt | gameover | clear | won
local stateTimer
local levelIndex, level, ox
local player, goblins, objects, spikes, effects, boss, shots
local hearts, keysTaken, doorsOpened, doorsLeft, walkDirty, healed
local levelFrames, runFrames, hurtReason
local bestFrames

local function loadBest()
  local ok, v = pcall(pmem, 0)
  if ok and v and v > 0 then bestFrames = v end
end

local function saveBest()
  pcall(pmem, 0, bestFrames)
end

---------------------------------------------------------------- geometry

-- rectangles are {left, right, top, bottom}, inclusive
local function rect4(x, y, l, r, t, b)
  return { x + l, x + r, y + t, y + b }
end

local function intersects(p, q)
  return p[1] <= q[2] and q[1] <= p[2] and p[3] <= q[4] and q[3] <= p[4]
end

-- Body used against walls and objects. It is narrower and shorter than the
-- 16x16 sprite (the head may overlap the wall above), so characters fit
-- through the two-tile corridors without pixel-perfect alignment.
local function body(x, y) return rect4(x, y, -6, 5, -3, 7) end

-- Smaller box for getting hurt, so near misses stay near misses.
local function hurtbox(x, y) return rect4(x, y, -4, 3, -1, 6) end

local function tileBox(o) return rect4(o.x, o.y, -8, 7, -8, 7) end

local function solidAt(px, py)
  return mget(ox + px // 8, py // 8) >= 128
end

local function hitsWall(x, y)
  local b = body(x, y)
  return solidAt(b[1], b[3]) or solidAt(b[2], b[3])
      or solidAt(b[1], b[4]) or solidAt(b[2], b[4])
end

-- Same test for bodies wider than a tile: sample every 7px along the box.
local function boxHitsWall(b)
  local x = b[1]
  while true do
    local y = b[3]
    while true do
      if solidAt(x, y) then return true end
      if y >= b[4] then break end
      y = math.min(y + 7, b[4])
    end
    if x >= b[2] then break end
    x = math.min(x + 7, b[2])
  end
  return false
end

local function sign(v)
  if v > 0 then return 1 elseif v < 0 then return -1 end
  return 0
end

---------------------------------------------------------------- objects

-- Applies every object the character would touch at (x, y).
-- Returns true when one of them blocks the move.
local function touchObjects(e, x, y)
  local blocked = false
  local b = body(x, y)
  for i = #objects, 1, -1 do
    local o = objects[i]
    if intersects(b, tileBox(o)) then
      if o.kind == "key" then
        if e == player then
          player.keys = player.keys + 1
          keysTaken = keysTaken + 1
          table.remove(objects, i)
          sfx(SFX_KEY, 36, 32, 0, 8, 1)
        end
      elseif o.kind == "door" then
        if e == player and player.keys > 0 then
          player.keys = player.keys - 1
          doorsOpened = doorsOpened + 1
          doorsLeft = doorsLeft - 1
          walkDirty = true
          table.remove(objects, i)
          sfx(SFX_DOOR, 60, 30, 0, 8, 1)
        else
          blocked = true
        end
      end
    end
  end
  return blocked
end

---------------------------------------------------------------- movement

local function tryMove(e, dx, dy)
  local nx, ny = e.x + dx, e.y + dy
  if hitsWall(nx, ny) or touchObjects(e, nx, ny) then
    return false
  end
  e.x, e.y = nx, ny
  return true
end

-- When a wall blocks the move, look up to 5px sideways for a gap and
-- step towards it. This is what lets you round corners and enter the
-- corridors by just holding a direction.
local function moveWithSlide(e, dx, dy)
  if not hitsWall(e.x + dx, e.y + dy) then
    return tryMove(e, dx, dy)
  end
  for off = 1, 5 do
    for _, s in ipairs({ off, -off }) do
      local sx, sy = 0, 0
      if dx ~= 0 then sy = s else sx = s end
      if not hitsWall(e.x + sx, e.y + sy)
          and not hitsWall(e.x + sx + dx, e.y + sy + dy) then
        return tryMove(e, sign(sx), sign(sy))
      end
    end
  end
  return false
end

local function animate(e)
  e.frame = e.frame + ANIM_SPEED
  if e.frame >= 3 then e.frame = 1 end
end

---------------------------------------------------------------- pathfinding
-- Goblins follow a distance field over an 8px grid. A cell is walkable
-- when a character standing on its anchor point fits there, which also
-- makes the straight move between two neighbouring walkable cells safe.

local GRID_W = 32
local walk, dist = {}, {}
local fieldFrom

local function cellIndex(cx, cy) return cy * GRID_W + cx end
local function anchor(cx, cy) return cx * 8, cy * 8 + 4 end

local function refreshWalkable()
  walk = {}
  for cy = 0, 16 do
    for cx = 1, 29 do
      local x, y = anchor(cx, cy)
      local ok = not hitsWall(x, y)
      if ok then
        local b = body(x, y)
        for _, o in ipairs(objects) do
          if o.kind == "door" and intersects(b, tileBox(o)) then ok = false end
        end
      end
      walk[cellIndex(cx, cy)] = ok
    end
  end
  fieldFrom = nil
end

local function nearestWalkable(x, y)
  local bx, by, best
  local cx0, cy0 = x // 8, (y - 4) // 8
  for cx = cx0 - 1, cx0 + 2 do
    for cy = cy0 - 1, cy0 + 2 do
      if walk[cellIndex(cx, cy)] then
        local ax, ay = anchor(cx, cy)
        local d = (ax - x) ^ 2 + (ay - y) ^ 2
        if not best or d < best then bx, by, best = cx, cy, d end
      end
    end
  end
  return bx, by
end

local function refreshField()
  local cx, cy = nearestWalkable(player.x, player.y)
  if not cx then return end
  local from = cellIndex(cx, cy)
  if from == fieldFrom then return end
  fieldFrom = from
  dist = { [from] = 0 }
  local queue, head = { { cx, cy } }, 1
  while head <= #queue do
    local c = queue[head]
    head = head + 1
    local d = dist[cellIndex(c[1], c[2])] + 1
    for _, s in ipairs(STEPS) do
      local nx, ny = c[1] + s[1], c[2] + s[2]
      local k = cellIndex(nx, ny)
      if walk[k] and not dist[k] then
        dist[k] = d
        queue[#queue + 1] = { nx, ny }
      end
    end
  end
end

---------------------------------------------------------------- level setup

local function newCharacter(x, y, facing, colorKey)
  return { x = x, y = y, facing = facing, frame = 1, colorKey = colorKey, keys = 0 }
end

local function newGoblin(x, y, wake, speed)
  local e = newCharacter(x, y, DOWN, 14)
  e.wake, e.speed, e.awake = wake, speed, false
  e.hp, e.stun, e.pushX, e.pushY = GOBLIN_HP, 0, 0, 0
  return e
end

local function faceTowards(e, dx, dy)
  if math.abs(dx) > math.abs(dy) then
    e.facing = dx > 0 and RIGHT or LEFT
  elseif dy ~= 0 then
    e.facing = dy > 0 and DOWN or UP
  end
end

---------------------------------------------------------------- boss
-- The Goblin King: a goblin drawn at twice the size. He cycles through
-- walking, a ring of fireballs and a charge. His armor stops the sword
-- unless he is casting or dazed, and he gets dazed (and harmless) when a
-- charge ends in a wall. At half health he speeds up, shoots more and
-- calls two goblins for help.

local BOSS_HP = 12
local BOSS_CYCLE = { "walk", "volley", "walk", "windup" }
local Boss = {}

function Boss.body(x, y) return rect4(x, y, -11, 10, -6, 14) end
function Boss.hurtbox(x, y) return rect4(x, y, -9, 8, -4, 12) end

function Boss.new(x, y)
  return { x = x, y = y, facing = DOWN, frame = 1, hp = BOSS_HP, mode = "walk",
    timer = 90, step = 1, invuln = 0, vx = 0, vy = 0, summoned = false }
end

function Boss.angry(b) return b.hp <= BOSS_HP // 2 end

-- The sword only hurts him while he is dazed or busy casting fireballs.
function Boss.open(b) return b.mode == "dazed" or b.mode == "volley" end

function Boss.move(b, dx, dy)
  if boxHitsWall(Boss.body(b.x + dx, b.y + dy)) then return false end
  b.x, b.y = b.x + dx, b.y + dy
  return true
end

function Boss.nextMove(b)
  b.step = b.step % #BOSS_CYCLE + 1
  b.mode = BOSS_CYCLE[b.step]
  if b.mode == "walk" then
    b.timer = Boss.angry(b) and 70 or 110
  elseif b.mode == "volley" then
    b.timer = 40
  else
    b.timer = Boss.angry(b) and 35 or 45
  end
end

function Boss.fire(b, angle, speed)
  shots[#shots + 1] = { x = b.x, y = b.y + 2,
    vx = math.cos(angle) * speed, vy = math.sin(angle) * speed }
end

function Boss.volley(b)
  local n = Boss.angry(b) and 12 or 8
  local turn = (b.step // 2) % 2 * math.pi / n
  for i = 1, n do Boss.fire(b, i * 2 * math.pi / n + turn, 1.1) end
  if Boss.angry(b) then
    local aim = math.atan(player.y - b.y, player.x - b.x)
    for _, a in ipairs({ -0.3, 0, 0.3 }) do Boss.fire(b, aim + a, 1.6) end
  end
  sfx(SFX_DOOR, 20, 12, 1, 8, 3)
end

function Boss.update(b)
  if b.invuln > 0 then b.invuln = b.invuln - 1 end
  b.timer = b.timer - 1
  local dx, dy = player.x - b.x, player.y - b.y

  if b.mode == "walk" then
    local speed = Boss.angry(b) and 0.6 or 0.45
    local moved = false
    if math.abs(dy) > 1 and Boss.move(b, 0, sign(dy) * speed) then moved = true end
    if math.abs(dx) > 1 and Boss.move(b, sign(dx) * speed, 0) then moved = true end
    faceTowards(b, dx, dy)
    if moved then animate(b) end
    if b.timer <= 0 then Boss.nextMove(b) end

  elseif b.mode == "volley" then
    if b.timer == 15 then Boss.volley(b) end
    if b.timer <= 0 then Boss.nextMove(b) end

  elseif b.mode == "windup" then
    faceTowards(b, dx, dy)
    if b.timer <= 0 then
      local len = math.max(1, math.sqrt(dx * dx + dy * dy))
      b.vx, b.vy = dx / len, dy / len
      b.mode, b.timer = "charge", 80
    end

  elseif b.mode == "charge" then
    -- he speeds up over the first frames, which leaves a moment to step
    -- aside; small sub-steps so he can't skip through a wall
    local top = Boss.angry(b) and 3 or 2.5
    local speed = math.min(top, 0.6 + (80 - b.timer) * 0.1)
    local mx, my = b.vx * speed, b.vy * speed
    local steps = math.ceil(math.max(math.abs(mx), math.abs(my)))
    local wall = false
    for _ = 1, steps do
      local okX = Boss.move(b, mx / steps, 0)
      local okY = Boss.move(b, 0, my / steps)
      if (not okX and math.abs(b.vx) >= math.abs(b.vy))
          or (not okY and math.abs(b.vy) > math.abs(b.vx)) then
        wall = true
        break
      end
    end
    animate(b)
    if wall then
      sfx(SFX_DOOR, 12, 20, 1, 8, 0)
      b.mode, b.timer = "dazed", Boss.angry(b) and 60 or 80
    elseif b.timer <= 0 then
      Boss.nextMove(b)
    end

  elseif b.mode == "dazed" then
    if b.timer <= 0 then Boss.nextMove(b) end
  end

  if Boss.angry(b) and not b.summoned then
    b.summoned = true
    for _, m in ipairs(level.minions or {}) do
      local g = newGoblin(m[1], m[2], 0, 0.55)
      g.awake = true
      goblins[#goblins + 1] = g
      effects[#effects + 1] = { x = m[1], y = m[2], t = 0 }
    end
  end
end

function Boss.hit(b)
  b.hp = b.hp - 1
  b.invuln = 20
  local s = STEPS[player.facing]
  for _ = 1, 4 do Boss.move(b, s[1], s[2]) end
  if b.hp > 0 then
    sfx(SFX_KEY, 18, 8, 1, 8, 3)
    return
  end
  -- defeated: big poof, and his goblins run away
  for i = 0, 5 do
    effects[#effects + 1] = { x = b.x + (i % 3 - 1) * 10, y = b.y + (i // 3) * 10 - 4, t = -i * 4 }
  end
  for _, g in ipairs(goblins) do
    effects[#effects + 1] = { x = g.x, y = g.y, t = 0 }
  end
  goblins, shots, boss = {}, {}, nil
  sfx(SFX_DOOR, 24, 40, 1, 8, 1)
end

function Boss.draw(b)
  if b.invuln > 0 and (b.invuln // 3) % 2 == 1 then return end
  local shake = 0
  if b.mode == "windup" then shake = (b.timer // 2) % 2 * 2 - 1 end
  local x = b.x + shake
  local f = ENEMY_FRAMES[b.facing][math.floor(b.frame)]
  spr(f, x - 16, b.y - 16, 14, 2, 0, 0, 2, 2)
  -- crown
  local cy = b.y - 17
  rect(x - 6, cy, 13, 3, C_YELLOW)
  for _, i in ipairs({ -6, 0, 6 }) do tri(x + i - 2, cy, x + i + 2, cy, x + i, cy - 4, C_YELLOW) end
  pix(x, cy + 1, C_RED)
  if b.mode == "windup" then
    print("!", x, b.y - 29, C_DARK)
    print("!", x - 1, b.y - 30, C_RED)
  elseif b.mode == "volley" and b.timer > 15 then
    circ(x, b.y + 2, (40 - b.timer) // 6, C_ORANGE)
  elseif b.mode == "dazed" then
    for k = 0, 2 do
      local a = time() / 150 + k * 2.1
      pix(x + math.cos(a) * 10, b.y - 23 + math.sin(a) * 3, C_YELLOW)
    end
  end
end

---------------------------------------------------------------- level start

local function startLevel(n)
  levelIndex, level, ox = n, LEVELS[n], mapOffset(n)
  objects = {}
  for _, k in ipairs(level.keys) do
    objects[#objects + 1] = { kind = "key", sprite = SPR_KEY, x = k[1], y = k[2], colorKey = 6 }
  end
  for _, d in ipairs(level.doors) do
    objects[#objects + 1] = { kind = "door", sprite = SPR_DOOR, x = d[1], y = d[2], colorKey = 6 }
  end
  player = newCharacter(level.player[1], level.player[2], UP, 6)
  player.swing, player.cooldown = 0, 0
  goblins = {}
  for _, g in ipairs(level.goblins) do
    goblins[#goblins + 1] = newGoblin(g[1], g[2], g.wake, g.speed)
  end
  boss = level.boss and Boss.new(level.boss[1], level.boss[2]) or nil
  shots = {}
  effects = {}
  walkDirty = false
  spikes = {}
  for _, s in ipairs(level.spikes or {}) do
    spikes[#spikes + 1] = { x = s[1] * 8, y = s[2] * 8, phase = s[3] }
  end
  keysTaken, doorsOpened, doorsLeft = 0, 0, #level.doors
  levelFrames = 0
  refreshWalkable()
end

local function startRun()
  hearts, runFrames = MAX_HEARTS, 0
  startLevel(START_LEVEL)
end

---------------------------------------------------------------- update

local function swordBox()
  local h = SWORD[player.facing].hit
  return rect4(player.x, player.y, h[1], h[2], h[3], h[4])
end

local function hitGoblins()
  local box = swordBox()
  for i = #goblins, 1, -1 do
    local g = goblins[i]
    if g.hitBySwing ~= player.swingId and intersects(box, body(g.x, g.y)) then
      g.hitBySwing = player.swingId
      g.awake = true
      g.hp = g.hp - 1
      g.stun = STUN_FRAMES
      local s = STEPS[player.facing]
      g.pushX, g.pushY = s[1] * KNOCKBACK, s[2] * KNOCKBACK
      if g.hp <= 0 then
        table.remove(goblins, i)
        effects[#effects + 1] = { x = g.x, y = g.y, t = 0 }
        sfx(SFX_DOOR, 30, 20, 1, 8, 2)
      else
        sfx(SFX_KEY, 24, 8, 1, 8, 3)
      end
    end
  end
  if boss and boss.invuln == 0 and boss.hitBySwing ~= player.swingId
      and intersects(box, Boss.body(boss.x, boss.y)) then
    boss.hitBySwing = player.swingId
    if Boss.open(boss) then
      Boss.hit(boss)
    else
      -- armored: the blade bounces off with a spark
      effects[#effects + 1] = { x = (box[1] + box[2]) // 2, y = (box[3] + box[4]) // 2, t = 12 }
      sfx(SFX_KEY, 70, 6, 1, 6, 0)
    end
  end
end

-- Z or X swings the sword. You stand still while swinging.
local function updateSword()
  if player.cooldown > 0 then player.cooldown = player.cooldown - 1 end
  if player.swing > 0 then
    player.swing = player.swing - 1
    hitGoblins()
    if player.swing == 0 then player.cooldown = SWING_COOLDOWN end
    return true
  end
  if player.cooldown == 0 and (btnp(4) or btnp(5)) then
    player.swing = SWING_FRAMES
    player.swingId = (player.swingId or 0) + 1
    hitGoblins()
    return true
  end
  return false
end

local function updatePlayer()
  if updateSword() then return end
  local moving, held = false, 0
  for b = 0, 3 do
    if btn(b) then held = held + 1 end
  end
  -- slide around corners only with a single direction held, otherwise
  -- the slide of one key can undo the step of the other
  local move = held == 1 and moveWithSlide or tryMove
  for b = 0, 3 do
    if btn(b) then
      local s = STEPS[b + 1]
      player.facing = b + 1
      if move(player, s[1] * PLAYER_SPEED, s[2] * PLAYER_SPEED) then
        moving = true
      end
    end
  end
  if moving then animate(player) end
end

local function shouldWake(g)
  if g.wake == "door" then return doorsOpened > 0 end
  if g.wake == "key" then return keysTaken > 0 end
  return levelFrames >= g.wake
end

local function stepTowards(g, tx, ty)
  local dx, dy = tx - g.x, ty - g.y
  local mx = sign(dx) * math.min(g.speed, math.abs(dx))
  local my = sign(dy) * math.min(g.speed, math.abs(dy))
  local moved = false
  if my ~= 0 and tryMove(g, 0, my) then moved = true end
  if mx ~= 0 and tryMove(g, mx, 0) then moved = true end
  faceTowards(g, dx, dy)
  return moved
end

local function updateGoblin(g)
  if not g.awake then
    g.awake = shouldWake(g)
    if not g.awake then return end
  end
  -- knocked back and dazed after a sword hit
  if g.stun > 0 then
    g.stun = g.stun - 1
    for _ = 1, 3 do
      if g.pushX ~= 0 or g.pushY ~= 0 then
        local px, py = sign(g.pushX), sign(g.pushY)
        if not tryMove(g, px, py) then g.pushX, g.pushY = 0, 0 end
        g.pushX, g.pushY = g.pushX - px, g.pushY - py
      end
    end
    return
  end
  local tx, ty = player.x, player.y
  local cx, cy = nearestWalkable(g.x, g.y)
  local d = cx and dist[cellIndex(cx, cy)]
  if d and d > 1 then
    local best, bx, by = d
    for _, s in ipairs(STEPS) do
      local nd = dist[cellIndex(cx + s[1], cy + s[2])]
      if nd and nd < best then best, bx, by = nd, cx + s[1], cy + s[2] end
    end
    if bx then tx, ty = anchor(bx, by) end
  end
  if stepTowards(g, tx, ty) then animate(g) end
end

local function spikeState(s)
  local t = (levelFrames + s.phase) % SPIKE_PERIOD
  if t < SPIKE_UP then return "up" end
  if t >= SPIKE_WARN then return "warn" end
  return "down"
end

local function spikeHit()
  local h = hurtbox(player.x, player.y)
  for _, s in ipairs(spikes) do
    if spikeState(s) == "up"
        and intersects(h, { s.x + 2, s.x + 13, s.y + 2, s.y + 13 }) then
      return true
    end
  end
  return false
end

local function caught()
  local h = hurtbox(player.x, player.y)
  for _, g in ipairs(goblins) do
    if g.stun == 0 and intersects(h, hurtbox(g.x, g.y)) then return true end
  end
  return boss ~= nil and boss.mode ~= "dazed"
      and intersects(h, Boss.hurtbox(boss.x, boss.y))
end

local function updateShots()
  for i = #shots, 1, -1 do
    local s = shots[i]
    s.x, s.y = s.x + s.vx, s.y + s.vy
    if s.x < 0 or s.x >= 240 or s.y < 0 or s.y >= 136 or solidAt(s.x, s.y) then
      table.remove(shots, i)
    end
  end
end

local function shotHit()
  local h = hurtbox(player.x, player.y)
  for _, s in ipairs(shots) do
    if s.x >= h[1] - 1 and s.x <= h[2] + 1 and s.y >= h[3] - 1 and s.y <= h[4] + 1 then
      return true
    end
  end
  return false
end

local function exitOpen() return doorsLeft == 0 and boss == nil end

local function reachedExit()
  local x0 = level.exit * 8 + 4
  return exitOpen() and player.y - 3 <= EXIT_Y
      and player.x >= x0 and player.x <= x0 + 24
end

local function startPressed()
  return btnp(1) or btnp(4) or btnp(5)
end

---------------------------------------------------------------- drawing

local function shadowPrint(text, x, y, color)
  print(text, x + 1, y + 1, C_DARK)
  print(text, x, y, color)
end

local function centerPrint(text, y, color)
  local w = #text * 6 - 1 -- default font: 6px per character
  shadowPrint(text, (240 - w) // 2, y, color)
end

local function formatTime(frames)
  return string.format("%.1fs", frames / 60)
end

local function drawSpike(s)
  local st = spikeState(s)
  rect(s.x + 1, s.y + 1, 14, 14, C_PLUM)
  for _, p in ipairs({ { 4, 4 }, { 11, 4 }, { 4, 11 }, { 11, 11 } }) do
    local x, y = s.x + p[1], s.y + p[2]
    if st == "up" then
      tri(x - 2, y + 2, x + 2, y + 2, x, y - 4, C_WHITE)
      line(x, y - 4, x + 2, y + 2, C_GREY)
    elseif st == "warn" then
      tri(x - 1, y + 2, x + 1, y + 2, x, y, C_GREY)
    else
      rect(x - 1, y, 3, 2, C_DARK)
    end
  end
end

local function drawCharacter(e, frames)
  local f = frames[e.facing][math.floor(e.frame)]
  spr(f, e.x - 8, e.y - 8, e.colorKey, 1, 0, 0, 2, 2)
end

local function drawWorld()
  cls(C_DARK)
  map(ox, 0, 30, 17, 0, 0)
  for _, s in ipairs(spikes) do drawSpike(s) end
  for _, o in ipairs(objects) do
    spr(o.sprite, o.x - 8, o.y - 8, o.colorKey, 1, 0, 0, 2, 2)
  end
  -- draw characters top to bottom so overlaps look right
  local list = { player }
  for _, g in ipairs(goblins) do list[#list + 1] = g end
  if boss then list[#list + 1] = boss end
  table.sort(list, function(a, b) return a.y < b.y end)
  for _, e in ipairs(list) do
    if e == player then
      drawCharacter(e, PLAYER_FRAMES)
    elseif e == boss then
      Boss.draw(e)
    elseif e.stun == 0 or (e.stun // 3) % 2 == 0 then
      drawCharacter(e, ENEMY_FRAMES)
    end
  end
  if player.swing > 0 then
    local sw = SWORD[player.facing]
    local f = sw.frames[3 - (player.swing - 1) * 3 // SWING_FRAMES]
    spr(f, player.x + sw.dx, player.y + sw.dy, 0, 1, 0, 0, 2, 2)
  end
  for _, g in ipairs(goblins) do
    if not g.awake then
      local bob = (time() // 400) % 2
      print("z", g.x + 4, g.y - 14 - bob, C_WHITE)
    elseif g.hp < GOBLIN_HP then
      for i = 1, GOBLIN_HP do
        rect(g.x - 7 + (i - 1) * 5, g.y - 12, 4, 2, i <= g.hp and C_RED or C_PLUM)
      end
    end
  end
  for _, s in ipairs(shots) do
    circ(s.x, s.y, 2, C_ORANGE)
    pix(s.x, s.y, C_YELLOW)
  end
  for i = #effects, 1, -1 do
    local fx = effects[i]
    fx.t = fx.t + 1
    if fx.t >= 0 then -- a negative t delays the puff
      circb(fx.x, fx.y, fx.t // 2 + 2, fx.t < 8 and C_WHITE or C_GREY)
      circb(fx.x, fx.y, fx.t // 4, C_GREY)
    end
    if fx.t > 18 then table.remove(effects, i) end
  end
end

-- Only a small circle around the player is lit. Goblins in the dark
-- still show their eyes, so it stays fair.
local function drawDarkness()
  local r = DARK_RADIUS + math.sin(time() / 180) * 1.5
  local inner = (r - 10) ^ 2
  local px, py = player.x, player.y + 2
  for cy = 0, 33 do
    for cx = 0, 59 do
      local d = (cx * 4 + 2 - px) ^ 2 + (cy * 4 + 2 - py) ^ 2
      if d > r * r or (d > inner and (cx + cy) % 2 == 0) then
        rect(cx * 4, cy * 4, 4, 4, C_DARK)
      end
    end
  end
  for _, g in ipairs(goblins) do
    if g.awake and (time() // 600) % 4 ~= 0 then
      pix(g.x - 3, g.y - 2, C_RED); pix(g.x + 2, g.y - 2, C_RED)
    end
  end
end

local function drawHud()
  local goal
  if boss then
    goal = "Defeat the Goblin King!"
    rect(70, 123, 100, 7, C_DARK)
    rectb(70, 123, 100, 7, C_WHITE)
    rect(72, 125, 96 * boss.hp // BOSS_HP, 3, C_RED)
  elseif level.boss then
    goal = "The king is down! Run!"
  elseif exitOpen() then
    goal = "Reach the exit!"
  elseif player.keys > 0 then
    goal = "Open the door"
  else
    goal = "Find the key"
  end
  shadowPrint(goal, 4, 4, C_YELLOW)
  shadowPrint(formatTime(runFrames), 200, 4, C_WHITE)
  for i = 1, hearts do
    spr(SPR_HEART, 2 + (i - 1) * 14, 120, 14, 1, 0, 0, 2, 2)
  end
  if player.keys > 0 then
    spr(SPR_KEY, 48, 120, 6, 1, 0, 0, 2, 2)
  end
  shadowPrint(string.format("Level %d/%d", levelIndex, #LEVELS), 182, 126, C_WHITE)
  -- blinking arrow over the exit once it is open
  if exitOpen() and (time() // 300) % 2 == 0 then
    local x = level.exit * 8 + 16
    tri(x, 18, x - 5, 24, x + 5, 24, C_GREEN)
  end
end

local function drawScene()
  drawWorld()
  if level.dark then drawDarkness() end
  drawHud()
end

local function drawIntro()
  cls(C_DARK)
  spr(SPR_TITLE, 78, 12, 0, 1, 0, 0, 12, 4)
  centerPrint("Grab the key, open the door,", 52, C_WHITE)
  centerPrint("and reach the exit.", 62, C_WHITE)
  centerPrint("Don't let the goblins catch you!", 72, C_RED)
  centerPrint("Arrows: move   Z/X: sword (3 hits)", 86, C_GREY)
  centerPrint(string.format("%d levels, %d hearts", #LEVELS, MAX_HEARTS), 96, C_GREY)
  if (time() // 500) % 2 == 0 then
    centerPrint("Press DOWN or Z to start", 110, C_YELLOW)
  end
  if bestFrames then
    centerPrint("Best: " .. formatTime(bestFrames), 120, C_GREEN)
  end
  print("Luan G.", 200, 128, C_WHITE)
end

local function banner(title, sub, color)
  rect(0, 46, 240, sub and 34 or 22, C_DARK)
  centerPrint(title, 52, color)
  if sub then centerPrint(sub, 66, C_WHITE) end
end

---------------------------------------------------------------- main loop

local function setState(s)
  state = s
  stateTimer = 0
end

function TIC()
  stateTimer = stateTimer + 1

  if state == "intro" then
    drawIntro()
    if startPressed() then
      startRun()
      setState("banner")
    end

  elseif state == "banner" then
    drawScene()
    banner(string.format("Level %d: %s", levelIndex, level.name), level.hint, C_YELLOW)
    if stateTimer >= 90 then setState("play") end

  elseif state == "play" then
    levelFrames = levelFrames + 1
    runFrames = runFrames + 1
    updatePlayer()
    if walkDirty then
      walkDirty = false
      refreshWalkable()
    end
    refreshField()
    for _, g in ipairs(goblins) do updateGoblin(g) end
    if boss then Boss.update(boss) end
    updateShots()
    local hurt = (caught() and "CAUGHT!") or (spikeHit() and "OUCH! Spikes.")
      or (shotHit() and "BURNED!")
    if hurt then
      hurtReason = hurt
      hearts = hearts - 1
      setState("hurt")
    elseif reachedExit() then
      if levelIndex < #LEVELS then
        healed = hearts < MAX_HEARTS
        if healed then hearts = hearts + 1 end
        setState("clear")
      else
        setState("won")
        if not bestFrames or runFrames < bestFrames then
          bestFrames = runFrames
          level.newBest = true
          saveBest()
        end
      end
    end
    drawScene()

  elseif state == "hurt" then
    drawScene()
    if hearts > 0 then
      banner(hurtReason, hearts == 1 and "Last heart!" or "Try again...", C_RED)
      if stateTimer >= 75 then
        startLevel(levelIndex)
        setState("play")
      end
    else
      setState("gameover")
    end

  elseif state == "gameover" then
    drawScene()
    banner("GAME OVER", string.format("You reached level %d", levelIndex), C_RED)
    if stateTimer > 60 then
      centerPrint("Press DOWN or Z", 96, C_YELLOW)
      if startPressed() then setState("intro") end
    end

  elseif state == "clear" then
    drawScene()
    banner("LEVEL CLEAR!", healed and "+1 heart" or nil, C_GREEN)
    if stateTimer >= 60 then
      startLevel(levelIndex + 1)
      setState("banner")
    end

  elseif state == "won" then
    drawScene()
    banner("YOU ESCAPED!", "Total time: " .. formatTime(runFrames), C_GREEN)
    if level.newBest then centerPrint("New best!", 84, C_YELLOW) end
    if stateTimer > 30 then
      centerPrint("Press DOWN or Z to play again", 100, C_YELLOW)
      if startPressed() then
        level.newBest = nil
        setState("intro")
      end
    end
  end
end

loadBest()
startLevel(1)
setState("intro")
