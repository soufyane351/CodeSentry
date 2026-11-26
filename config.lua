-- config.lua
-- Galaxy Redeemer configuration.
--
-- Edit the values below to change behaviour; no changes to detector.lua,
-- history.lua or main.lua are required.

local config = {
  -- Default detection mode: "3" (three-word codes), "4" (four-digit codes)
  -- or "auto" (try four-digit first, then three-word).
  default_mode = "auto",

  -- Phrases that announce a code. Matching is case-insensitive and the code
  -- must follow the prefix. Prefixes ending in ":" are recommended because
  -- bare phrases such as "new code" cause false positives in normal chat.
  prefixes = {
    "new code:",
    "new codes:",
    "code:",
    "codes:",
    "redeem code:",
    "redeem:",
    "use code:",
  },

  -- true : a code is only accepted after one of the prefixes above.
  -- false: a message that consists of nothing but a code is accepted too.
  require_prefix = true,

  -- Where detected codes are stored. Relative paths are resolved against the
  -- project folder (the folder containing main.lua), not the current directory.
  history_path = "data/history.txt",

  -- How many history entries "--show-history" prints (most recent first kept).
  max_history_display = 20,
}

-- Returns a copy of the configuration with `overrides` applied. Used by the
-- command line and by the tests so the shared table is never modified.
function config.with(overrides)
  local copy = {}
  for k, v in pairs(config) do
    if type(v) ~= "function" then
      if type(v) == "table" then
        local t = {}
        for i, item in ipairs(v) do t[i] = item end
        copy[k] = t
      else
        copy[k] = v
      end
    end
  end
  for k, v in pairs(overrides or {}) do copy[k] = v end
  return copy
end

return config
