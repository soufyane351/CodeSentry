-- detector.lua
-- Detects and extracts codes from announcement text. Pure functions only:
-- no file access and no knowledge of history or the command line.
--
--   detector.detect(text, mode, cfg) -> result table
--
-- On success: { ok = true,  code = "ALPHA BETA GAMMA", mode = "3", format = "three-word" }
-- On failure: { ok = false, reason = "invalid_word_count", message = "..." }

local detector = {}

detector.FORMATS = { ["3"] = "three-word", ["4"] = "four-digit" }

local VALID_MODES = { ["3"] = true, ["4"] = true, auto = true }

local MESSAGES = {
  invalid_input       = "input is not a string",
  empty_input         = "input is empty",
  no_prefix           = "no code announcement found",
  no_code             = "text does not consist of a code",
  invalid_word_count  = "a three-word code needs exactly 3 words",
  invalid_words       = "code words may only contain letters, apostrophes and hyphens",
  no_digits           = "no numeric code found after the announcement prefix",
  invalid_digit_count = "a four-digit code needs exactly 4 digits",
  invalid_mode        = "mode must be 3, 4 or auto",
  invalid_config      = "invalid configuration",
}

local WORD_PATTERN = "^%a[%a'%-]*$"

local function fail(reason, detail)
  local message = MESSAGES[reason] or reason
  if detail then message = message .. " (" .. detail .. ")" end
  return { ok = false, reason = reason, message = message }
end

local function success(code, mode)
  return { ok = true, code = code, mode = mode, format = detector.FORMATS[mode] }
end

function detector.is_valid_mode(mode)
  return VALID_MODES[tostring(mode):lower()] == true
end

-- Collapses horizontal whitespace; newlines are kept so that a code is only
-- read from the line that carries the prefix.
local function normalize(text)
  text = text:gsub("\r", ""):gsub("\194\160", " "):gsub("[ \t\f\v]+", " ")
  return text
end

local function clean_prefix(p)
  p = p:lower():gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  return p
end

-- Validates the parts of the configuration used here and returns the
-- normalized prefix list, or nil plus an error message.
local function compile_prefixes(cfg)
  if type(cfg) ~= "table" then return nil, "config must be a table" end
  if cfg.require_prefix ~= nil and type(cfg.require_prefix) ~= "boolean" then
    return nil, "require_prefix must be true or false"
  end
  local list = cfg.prefixes
  if type(list) ~= "table" then return nil, "prefixes must be a list of strings" end
  local out = {}
  for i, p in ipairs(list) do
    if type(p) ~= "string" then return nil, "prefix #" .. i .. " is not a string" end
    p = clean_prefix(p)
    if p == "" then return nil, "prefix #" .. i .. " is empty" end
    out[#out + 1] = p
  end
  if #out == 0 and cfg.require_prefix ~= false then
    return nil, "prefixes must contain at least one entry when require_prefix is true"
  end
  return out
end

local function is_alnum(ch)
  return ch ~= "" and ch:match("^%w$") ~= nil
end

-- Finds every place a prefix occurs as a whole phrase. Candidates that end
-- furthest into the text come first, so "redeem code:" beats "redeem:" etc.
local function find_candidates(norm, prefixes)
  local lower = norm:lower()
  local found = {}
  for _, p in ipairs(prefixes) do
    local init = 1
    while true do
      local s, e = lower:find(p, init, true)
      if not s then break end
      local before = s > 1 and lower:sub(s - 1, s - 1) or ""
      local after = lower:sub(e + 1, e + 1)
      local ok = not is_alnum(before)
      if ok and is_alnum(p:sub(-1)) and is_alnum(after) then ok = false end
      if ok then found[#found + 1] = { start = s, stop = e } end
      init = s + 1
    end
  end
  table.sort(found, function(a, b)
    if a.stop ~= b.stop then return a.stop > b.stop end
    return a.start < b.start
  end)
  return found
end

-- The text after a prefix, up to the end of that line or the first sentence
-- punctuation mark.
local function segment_after(norm, stop)
  local line = norm:sub(stop + 1):match("^[^\n]*")
  return line:match("^[^%.!%?;,]*")
end

-- Splits on whitespace and trims non-alphanumeric characters (quotes,
-- markdown asterisks, trailing punctuation) from both ends of each token.
local function tokenize(segment)
  local tokens = {}
  for raw in segment:gmatch("%S+") do
    local t = raw:gsub("^[^%w]+", ""):gsub("[^%w]+$", "")
    if t ~= "" then tokens[#tokens + 1] = t end
  end
  return tokens
end

local function parse_three(tokens)
  if #tokens ~= 3 then
    return fail("invalid_word_count", "found " .. #tokens .. " word(s)")
  end
  local words = {}
  for i, t in ipairs(tokens) do
    if not t:match(WORD_PATTERN) then return fail("invalid_words", '"' .. t .. '"') end
    words[i] = t:upper()
  end
  return success(table.concat(words, " "), "3")
end

-- After a prefix the first all-digit token is the code candidate; anything
-- after it ("expires soon") is ignored.
local function parse_four(tokens)
  for _, t in ipairs(tokens) do
    if t:match("^%d+$") then
      if #t ~= 4 then return fail("invalid_digit_count", "found " .. #t .. " digit(s)") end
      return success(t, "4")
    end
  end
  return fail("no_digits")
end

-- Without a prefix the whole message must be the code and nothing else.
local function parse_bare(tokens, mode)
  if mode == "3" then
    if #tokens == 0 then return fail("no_code") end
    for _, t in ipairs(tokens) do
      if not t:match(WORD_PATTERN) then return fail("no_code") end
    end
    return parse_three(tokens)
  end
  if #tokens == 1 and tokens[1]:match("^%d+$") then return parse_four(tokens) end
  return fail("no_code")
end

local function detect_single(norm, mode, prefixes, require_prefix)
  local candidates = find_candidates(norm, prefixes)
  if #candidates > 0 then
    local first_failure
    for _, c in ipairs(candidates) do
      local tokens = tokenize(segment_after(norm, c.stop))
      local r = (mode == "3") and parse_three(tokens) or parse_four(tokens)
      if r.ok then return r end
      first_failure = first_failure or r
    end
    return first_failure
  end
  if require_prefix then return fail("no_prefix") end
  return parse_bare(tokenize(norm), mode)
end

-- Detects a code in `text`.
--   mode: "3", "4" or "auto" (a number is accepted too); nil uses cfg.default_mode.
--   cfg : configuration table (defaults to the project's config.lua).
function detector.detect(text, mode, cfg)
  if cfg == nil then cfg = require("config") end
  local prefixes, err = compile_prefixes(cfg)
  if not prefixes then return fail("invalid_config", err) end
  local require_prefix = cfg.require_prefix ~= false

  if mode == nil then mode = cfg.default_mode or "auto" end
  mode = tostring(mode):lower()
  if not VALID_MODES[mode] then return fail("invalid_mode", "got " .. mode) end

  if type(text) ~= "string" then return fail("invalid_input", "got " .. type(text)) end
  local norm = normalize(text)
  if norm:match("^%s*$") then return fail("empty_input") end

  if mode ~= "auto" then return detect_single(norm, mode, prefixes, require_prefix) end

  local r4 = detect_single(norm, "4", prefixes, require_prefix)
  if r4.ok then return r4 end
  local r3 = detect_single(norm, "3", prefixes, require_prefix)
  if r3.ok then return r3 end
  -- Report the more specific failure.
  if r4.reason == "invalid_digit_count" then return r4 end
  return r3
end

return detector
