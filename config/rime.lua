local assoc_dict = {}
local PAGE_SIZE = 9

local PROP_ACTIVE = "ms_assoc_active"
local PROP_KEY = "ms_assoc_key"
local PROP_PENDING = "ms_assoc_pending"
local PROP_PAGE = "ms_assoc_page"
local PROP_PAGING = "ms_assoc_paging"

local modifier_keys = {
  Shift_L = true,
  Shift_R = true,
  Control_L = true,
  Control_R = true,
  Alt_L = true,
  Alt_R = true,
}

local shift_num_map = {
  ["Shift+1"] = 1, ["exclam"] = 1, ["Shift+exclam"] = 1,
  ["Shift+2"] = 2, ["at"] = 2, ["Shift+at"] = 2,
  ["Shift+3"] = 3, ["numbersign"] = 3, ["Shift+numbersign"] = 3,
  ["Shift+4"] = 4, ["dollar"] = 4, ["Shift+dollar"] = 4,
  ["Shift+5"] = 5, ["percent"] = 5, ["Shift+percent"] = 5,
  ["Shift+6"] = 6, ["asciicircum"] = 6, ["Shift+asciicircum"] = 6,
  ["Shift+7"] = 7, ["ampersand"] = 7, ["Shift+ampersand"] = 7,
  ["Shift+8"] = 8, ["asterisk"] = 8, ["Shift+asterisk"] = 8,
  ["Shift+9"] = 9, ["parenleft"] = 9, ["Shift+parenleft"] = 9,
}

local function utf8_chars(str)
  local chars = {}
  for ch in str:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    table.insert(chars, ch)
  end
  return chars
end

local function load_assoc_dict()
  local dir = nil
  if rime_api and rime_api.get_user_data_dir then
    dir = rime_api.get_user_data_dir()
  end
  if not dir or dir == "" then
    local home = os.getenv("HOME") or ""
    dir = home .. "/.config/ibus/rime"
  end
  local path = dir .. "/assoc.txt"
  local file = io.open(path, "r")
  if not file then return end
  for line in file:lines() do
    local key, vals = line:match("^([^\t]+)\t(.+)$")
    if key and vals then
      assoc_dict[key] = utf8_chars(vals)
    end
  end
  file:close()
end

load_assoc_dict()

local function clear_assoc(ctx)
  ctx:set_property(PROP_ACTIVE, "")
  ctx:set_property(PROP_KEY, "")
  ctx:set_property(PROP_PENDING, "")
  ctx:set_property(PROP_PAGE, "0")
  ctx:set_property(PROP_PAGING, "")
end

local function get_assoc_candidates(ctx)
  local key = ctx:get_property(PROP_KEY)
  if not key or key == "" then return nil end
  return assoc_dict[key]
end

local function is_assoc_open(ctx)
  return ctx:get_property(PROP_ACTIVE) == "1" and ctx.input == "`"
end

local function processor_init(env)
  env.shift_pressed_alone = false
  env.swallow_shift_release = false

  env.commit_conn = env.engine.context.commit_notifier:connect(function(ctx)
    -- 透過點擊候選或 Rime 內建 commit 確認關聯字時，不連鎖觸發下一輪關聯字
    if ctx:get_property(PROP_ACTIVE) == "1" then
      clear_assoc(ctx)
      return
    end
    local text = ctx:get_commit_text()
    if not text or text == "" then
      ctx:set_property(PROP_PENDING, "")
      return
    end
    local chars = utf8_chars(text)
    local last_char = chars[#chars]
    if last_char and assoc_dict[last_char] then
      ctx:set_property(PROP_PENDING, last_char)
    else
      ctx:set_property(PROP_PENDING, "")
    end
  end)

  env.update_conn = env.engine.context.update_notifier:connect(function(ctx)
    if ctx:get_property(PROP_PAGING) == "1" then
      return
    end
    local pending_key = ctx:get_property(PROP_PENDING)
    if pending_key and pending_key ~= "" and ctx.input == "" then
      ctx:set_property(PROP_PENDING, "")
      if assoc_dict[pending_key] then
        ctx:set_property(PROP_KEY, pending_key)
        ctx:set_property(PROP_PAGE, "0")
        ctx:set_property(PROP_ACTIVE, "1")
        ctx.input = "`"
        return
      end
    end
    if ctx:get_property(PROP_ACTIVE) == "1" and ctx.input ~= "`" then
      clear_assoc(ctx)
    end
  end)
end

local function processor_fini(env)
  if env.commit_conn then env.commit_conn:disconnect() end
  if env.update_conn then env.update_conn:disconnect() end
end

local function turn_assoc_page(ctx, delta)
  local candidates = get_assoc_candidates(ctx)
  if candidates and #candidates > PAGE_SIZE then
    local total_pages = math.ceil(#candidates / PAGE_SIZE)
    local page = tonumber(ctx:get_property(PROP_PAGE)) or 0
    page = (page + delta + total_pages) % total_pages
    ctx:set_property(PROP_PAGE, tostring(page))
    ctx:set_property(PROP_PAGING, "1")
    ctx:clear()
    ctx.input = "`"
    ctx:set_property(PROP_PAGING, "")
  end
end

local function processor_func(key, env)
  local ctx = env.engine.context
  local repr = key:repr()
  local is_shift = repr:find("Shift_L") or repr:find("Shift_R")

  -- 處理按鍵放開事件
  if key:release() then
    if is_shift then
      -- 剛用 Shift+數字 選完關聯字時，吃掉放開事件，避免觸發中英切換
      if env.swallow_shift_release then
        env.swallow_shift_release = false
        return 1 -- kAccepted
      end
      -- 關聯字視窗開啟時單按 Shift 放開：關閉視窗並切換為英文模式
      if is_assoc_open(ctx) and env.shift_pressed_alone then
        env.shift_pressed_alone = false
        clear_assoc(ctx)
        ctx:clear()
        ctx:set_option("ascii_mode", true)
        return 1 -- kAccepted
      end
    end
    return 2 -- kNoop
  end

  -- 關聯字選單開啟時的按鍵處理
  if is_assoc_open(ctx) then
    if is_shift then
      env.shift_pressed_alone = true
      return 1 -- kAccepted（不傳給 ascii_composer）
    end
    env.shift_pressed_alone = false

    if modifier_keys[repr] then
      return 2 -- kNoop
    end

    local shift_idx = shift_num_map[repr]
    if shift_idx then
      local candidates = get_assoc_candidates(ctx)
      local page = tonumber(ctx:get_property(PROP_PAGE)) or 0
      local ch = candidates and candidates[page * PAGE_SIZE + shift_idx]
      if ch then
        clear_assoc(ctx)
        env.swallow_shift_release = true
        ctx:clear()
        env.engine:commit_text(ch)
      end
      return 1 -- kAccepted
    elseif repr == "space" or repr == "Page_Down" or repr == "equal" or repr == "Down" then
      turn_assoc_page(ctx, 1)
      return 1 -- kAccepted
    elseif repr == "Page_Up" or repr == "minus" or repr == "Up" then
      turn_assoc_page(ctx, -1)
      return 1 -- kAccepted
    elseif repr == "BackSpace" or repr == "Escape" then
      -- 僅關閉關聯字視窗，維持中文輸入模式
      clear_assoc(ctx)
      ctx:clear()
      return 1 -- kAccepted
    else
      clear_assoc(ctx)
      ctx:clear()
      return 2 -- kNoop
    end
  end

  -- 微軟速成空白鍵分流：僅單碼字根（a-z）按空白鍵直接確認，雙碼交由 key_binder 翻頁
  if repr == "space" and ctx:is_composing() then
    if ctx.input:match("^[a-z]$") then
      ctx:commit()
      return 1 -- kAccepted
    end
  end

  return 2 -- kNoop
end

ms_quick_processor = {
  init = processor_init,
  func = processor_func,
  fini = processor_fini,
}

function ms_quick_assoc_translator(input, seg, env)
  local ctx = env.engine.context
  if is_assoc_open(ctx) and input == "`" then
    local candidates = get_assoc_candidates(ctx)
    if not candidates then return end
    local page = tonumber(ctx:get_property(PROP_PAGE)) or 0
    local start_idx = page * PAGE_SIZE + 1
    local end_idx = math.min(start_idx + PAGE_SIZE - 1, #candidates)
    for i = start_idx, end_idx do
      yield(Candidate("assoc", seg.start, seg._end, candidates[i], ""))
    end
  end
end

function ms_quick_assoc_filter(input, env)
  local ctx = env.engine.context
  local assoc_only = is_assoc_open(ctx)
  for cand in input:iter() do
    if not assoc_only or cand.type == "assoc" then
      yield(cand)
    end
  end
end
