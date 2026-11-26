-- history.lua
-- Remembers detected codes, rejects duplicates and persists them to a text
-- file. One line per code: <UTC timestamp> TAB <format> TAB <code>.
-- Blank lines and lines starting with "#" are ignored when loading.

local History = {}
History.__index = History

local function now()
  return os.date("!%Y-%m-%dT%H:%M:%SZ")
end

local function field(value)
  return (tostring(value):gsub("%c", " "))
end

-- Creates a history. `path` is the storage file; nil keeps everything in memory.
function History.new(path)
  if path ~= nil and type(path) ~= "string" then
    return nil, "history path must be a string or nil"
  end
  local self = setmetatable({}, History)
  self.path = path
  self.entries = {}
  self.index = {}
  self.skipped = 0
  return self
end

-- Reads the file. A missing file counts as an empty history. Returns true,
-- or nil plus an error message.
function History:load()
  self.entries, self.index, self.skipped = {}, {}, 0
  if not self.path then return true end

  local f, err, errno = io.open(self.path, "r")
  if not f then
    if errno == 2 then return true end
    return nil, "cannot read history file: " .. tostring(err)
  end

  for line in f:lines() do
    line = line:gsub("\r$", "")
    if line:match("%S") and not line:match("^%s*#") then
      local time, format, code = line:match("^([^\t]*)\t([^\t]*)\t(.+)$")
      if code and code:match("%S") then
        if not self.index[code] then
          local entry = { time = time, format = format, code = code }
          self.entries[#self.entries + 1] = entry
          self.index[code] = entry
        end
      else
        self.skipped = self.skipped + 1
      end
    end
  end
  f:close()
  return true
end

function History:has(code)
  return self.index[code] ~= nil
end

function History:count()
  return #self.entries
end

-- Returns a copy of the entries, oldest first.
function History:list()
  local out = {}
  for i, e in ipairs(self.entries) do
    out[i] = { time = e.time, format = e.format, code = e.code }
  end
  return out
end

-- Adds a code. Returns "added", entry | "duplicate", existing_entry |
-- nil, error_message. The file is written before memory is updated, so a
-- failed write never leaves a code remembered but unsaved.
function History:add(code, format)
  if type(code) ~= "string" or not code:match("%S") then
    return nil, "invalid code"
  end
  if code:find("%c") then
    return nil, "invalid code: control characters are not allowed"
  end
  local existing = self.index[code]
  if existing then return "duplicate", existing end

  local entry = { time = now(), format = field(format or "unknown"), code = code }
  if self.path then
    local f, err = io.open(self.path, "a")
    if not f then return nil, "cannot write history file: " .. tostring(err) end
    local ok, werr = f:write(entry.time, "\t", entry.format, "\t", entry.code, "\n")
    f:close()
    if not ok then return nil, "cannot write history file: " .. tostring(werr) end
  end
  self.entries[#self.entries + 1] = entry
  self.index[code] = entry
  return "added", entry
end

-- Forgets every code and empties the file. Returns true or nil, error_message.
function History:clear()
  if self.path then
    local f, err = io.open(self.path, "w")
    if not f then return nil, "cannot write history file: " .. tostring(err) end
    f:close()
  end
  self.entries, self.index, self.skipped = {}, {}, 0
  return true
end

return History
