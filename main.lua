-- main.lua
-- Galaxy Redeemer: application entry point. Connects config.lua,
-- detector.lua and history.lua and provides the command line interface.
--
-- Run `lua main.lua --help` for usage.

local source = debug.getinfo(1, "S").source
local dir = source:sub(1, 1) == "@" and source:sub(2):match("^(.*)[/\\][^/\\]*$") or "."
local ROOT = dir
package.path = ROOT .. "/?.lua;" .. package.path

local config = require("config")
local detector = require("detector")
local History = require("history")

local App = {}
App.VERSION = "1.0.0"

-- Error output hook (replaceable in tests).
function App.err(message)
  io.stderr:write(message, "\n")
end

local USAGE = [[
Galaxy Redeemer - code detector for announcement text

Usage:
  lua main.lua [options] ["announcement text" ...]

With no text, --text or --file given, announcements are read from standard
input, one per line.

Options:
  -t, --text TEXT        Process one announcement.
  -f, --file PATH        Process every line of a text file.
      --stdin            Read announcements from standard input, silently.
  -m, --mode MODE        3 = three-word codes, 4 = four-digit codes,
                         auto = both (default: from config.lua).
      --bare             Also accept messages that contain only a code.
      --history-file P   Use a different history file.
      --show-history     Print stored codes.
      --clear-history    Delete all stored codes.
      --self-test        Run the test suite.
  -h, --help             Show this help.

Exit codes: 0 success, 1 runtime error or failed tests, 2 invalid usage.

Examples:
  lua main.lua "New code: ALPHA BETA GAMMA"
  lua main.lua --mode 4 --text "Code: 0042"
  lua main.lua --file announcements.txt
]]

local function is_absolute(p)
  return p:match("^/") ~= nil or p:match("^%a:[/\\]") ~= nil or p:match("^\\\\") ~= nil
end

local function resolve(p)
  if is_absolute(p) then return p end
  return ROOT .. "/" .. p
end

---------------------------------------------------------------------------
-- Processing
---------------------------------------------------------------------------

-- Runs detection and records the result.
-- ctx = { cfg = table, mode = "3"|"4"|"auto", history = History }
-- Returns { status = "new"|"duplicate"|"ignored"|"error", ... }
function App.process(text, ctx)
  local result = detector.detect(text, ctx.mode, ctx.cfg)
  if not result.ok then
    local fatal = result.reason == "invalid_mode" or result.reason == "invalid_config"
    return {
      status = fatal and "error" or "ignored",
      reason = result.reason,
      message = result.message,
    }
  end

  local state, info = ctx.history:add(result.code, result.format)
  if state == "added" then
    return { status = "new", code = result.code, format = result.format, time = info.time }
  elseif state == "duplicate" then
    return { status = "duplicate", code = result.code, format = result.format, time = info.time }
  end
  return { status = "error", code = result.code, reason = "history", message = info }
end

local LABELS = {
  new = "[NEW]       ",
  duplicate = "[DUPLICATE] ",
  ignored = "[IGNORED]   ",
  error = "[ERROR]     ",
}

-- Turns a process() result into one readable console line.
function App.format_status(r)
  local label = LABELS[r.status] or "[?]         "
  if r.status == "new" then
    return label .. r.format .. " code: " .. r.code
  elseif r.status == "duplicate" then
    return label .. r.format .. " code: " .. r.code .. " (first seen " .. tostring(r.time) .. ")"
  end
  return label .. tostring(r.message)
end

---------------------------------------------------------------------------
-- Command line
---------------------------------------------------------------------------

local VALUE_OPTIONS = {
  ["--text"] = "text", ["-t"] = "text",
  ["--file"] = "file", ["-f"] = "file",
  ["--mode"] = "mode", ["-m"] = "mode",
  ["--history-file"] = "history_file",
}

local FLAG_OPTIONS = {
  ["--help"] = "help", ["-h"] = "help",
  ["--self-test"] = "self_test",
  ["--show-history"] = "show_history",
  ["--clear-history"] = "clear_history",
  ["--bare"] = "bare",
  ["--stdin"] = "stdin",
}

local function parse_args(argv)
  local opts = { texts = {}, files = {} }
  local i = 1
  while i <= #argv do
    local a = argv[i]
    local name, inline = a:match("^(%-%-[%w%-]+)=(.*)$")
    name = name or a

    if VALUE_OPTIONS[name] then
      local value = inline
      if value == nil then
        i = i + 1
        value = argv[i]
        if value == nil then return nil, "option " .. name .. " needs a value" end
      end
      local key = VALUE_OPTIONS[name]
      if key == "text" then
        opts.texts[#opts.texts + 1] = value
      elseif key == "file" then
        opts.files[#opts.files + 1] = value
      else
        opts[key] = value
      end
    elseif FLAG_OPTIONS[name] then
      if inline ~= nil then return nil, "option " .. name .. " does not take a value" end
      opts[FLAG_OPTIONS[name]] = true
    elseif a:sub(1, 1) == "-" and #a > 1 then
      return nil, "unknown option: " .. a
    else
      opts.texts[#opts.texts + 1] = a
    end
    i = i + 1
  end
  return opts
end

local function print_history(history, limit)
  local entries = history:list()
  if #entries == 0 then
    print("History is empty.")
    return
  end
  local first = 1
  if limit and #entries > limit then
    first = #entries - limit + 1
    print(string.format("Showing the last %d of %d codes:", limit, #entries))
  else
    print(string.format("%d code(s) in history:", #entries))
  end
  for i = first, #entries do
    local e = entries[i]
    print(string.format("  %3d. %s  %-10s  %s", i, e.time, e.format, e.code))
  end
end

-- Processes a list of lines, printing one status line per non-empty line.
local function run_lines(lines, ctx, counts)
  for _, line in ipairs(lines) do
    if line:match("%S") then
      local r = App.process(line, ctx)
      counts[r.status] = counts[r.status] + 1
      print(App.format_status(r))
    end
  end
end

local function read_lines(handle)
  local lines = {}
  for line in handle:lines() do lines[#lines + 1] = line end
  return lines
end

function App.self_test()
  local path = ROOT .. "/tests/run.lua"
  local chunk, err = loadfile(path)
  if not chunk then
    App.err("Error: cannot load test suite: " .. tostring(err))
    return 1
  end
  local ok, suite = pcall(chunk)
  if not ok or type(suite) ~= "table" or type(suite.run) ~= "function" then
    App.err("Error: tests/run.lua did not return a test suite: " .. tostring(suite))
    return 1
  end
  local failed = suite.run()
  return failed == 0 and 0 or 1
end

-- Entry point. Returns a process exit code.
function App.main(argv)
  local opts, perr = parse_args(argv or {})
  if not opts then
    App.err("Error: " .. perr .. "\nRun with --help for usage.")
    return 2
  end
  if opts.help then
    print((USAGE:gsub("\n$", "")))
    return 0
  end
  if opts.self_test then return App.self_test() end

  local cfg = config.with({})
  if opts.bare then cfg.require_prefix = false end

  local mode = opts.mode or cfg.default_mode
  if not detector.is_valid_mode(mode) then
    App.err("Error: invalid mode '" .. tostring(mode) .. "'. Use 3, 4 or auto.")
    return 2
  end
  mode = tostring(mode):lower()

  if type(cfg.history_path) ~= "string" and not opts.history_file then
    App.err("Error: history_path in config.lua must be a string.")
    return 1
  end
  local history_path = resolve(opts.history_file or cfg.history_path)
  local history = History.new(history_path)
  local loaded, lerr = history:load()
  if not loaded then
    App.err("Error: " .. lerr)
    return 1
  end
  if history.skipped > 0 then
    App.err(string.format("Warning: skipped %d malformed line(s) in %s", history.skipped, history_path))
  end

  local did_admin = false
  if opts.clear_history then
    local ok, cerr = history:clear()
    if not ok then
      App.err("Error: " .. cerr)
      return 1
    end
    print("History cleared.")
    did_admin = true
  end
  if opts.show_history then
    print_history(history, cfg.max_history_display)
    did_admin = true
  end

  local has_input = #opts.texts > 0 or #opts.files > 0 or opts.stdin
  if did_admin and not has_input then return 0 end

  local ctx = { cfg = cfg, mode = mode, history = history }
  local counts = { new = 0, duplicate = 0, ignored = 0, error = 0 }
  local lines_processed = false

  for _, text in ipairs(opts.texts) do
    local r = App.process(text, ctx)
    counts[r.status] = counts[r.status] + 1
    print(App.format_status(r))
  end

  for _, path in ipairs(opts.files) do
    local f, ferr = io.open(path, "r")
    if not f then
      App.err("Error: cannot open " .. path .. ": " .. tostring(ferr))
      counts.error = counts.error + 1
    else
      local lines = read_lines(f)
      f:close()
      run_lines(lines, ctx, counts)
      lines_processed = true
    end
  end

  if opts.stdin or not has_input then
    if not has_input then
      print("Galaxy Redeemer " .. App.VERSION .. " - mode: " .. mode)
      print("Reading announcements from standard input, one per line.")
      print("Finish with Ctrl-D (Ctrl-Z then Enter on Windows).")
    end
    run_lines(read_lines(io.stdin), ctx, counts)
    lines_processed = true
  end

  if lines_processed then
    print(string.format("Summary: %d new, %d duplicate, %d ignored, %d error(s).",
      counts.new, counts.duplicate, counts.ignored, counts.error))
  end
  return counts.error > 0 and 1 or 0
end

-- Run only when executed as a script. When this file is loaded with
-- require() (as the tests do), Lua passes the module name and file path as
-- the chunk's arguments, which is how the two cases are told apart.
local module_name, module_path = ...
local loaded_as_module = module_name == "main"
  and type(module_path) == "string" and module_path:match("main%.lua$") ~= nil
local script = (arg and arg[0]) or ""
if not loaded_as_module and script:match("main%.lua$") then
  os.exit(App.main(arg), true)
end

return App
