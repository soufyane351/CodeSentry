-- tests/run.lua
-- Test suite for Galaxy Redeemer.
--
--   lua tests/run.lua        (run directly)
--   lua main.lua --self-test (run through the application)
--
-- Exit status is 0 when every test passes and 1 otherwise.

local source = debug.getinfo(1, "S").source
local dir = source:sub(1, 1) == "@" and source:sub(2):match("^(.*)[/\\][^/\\]*$") or "."
local ROOT = dir .. "/.."
package.path = ROOT .. "/?.lua;" .. package.path

local detector = require("detector")
local History = require("history")
local base_config = require("config")
local app = require("main")

local M = {}

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function eq(actual, expected, label)
  if actual ~= expected then
    error(string.format("%s: expected %q, got %q", label or "value", tostring(expected), tostring(actual)), 2)
  end
end

local function truthy(value, label)
  if not value then error((label or "value") .. ": expected a truthy value", 2) end
end

local function detect(text, mode, overrides)
  return detector.detect(text, mode, base_config.with(overrides))
end

local function expect_code(text, mode, code, overrides)
  local r = detect(text, mode, overrides)
  if not r.ok then
    error(string.format("expected a code in %q but got %s (%s)", tostring(text), tostring(r.reason), tostring(r.message)), 2)
  end
  eq(r.code, code, "code for " .. string.format("%q", text))
  return r
end

local function expect_reason(text, mode, reason, overrides)
  local r = detect(text, mode, overrides)
  if r.ok then
    error(string.format("expected %q to be rejected but got code %q", tostring(text), tostring(r.code)), 2)
  end
  eq(r.reason, reason, "reason for " .. string.format("%q", tostring(text)))
  return r
end

local temp_files = {}
local function temp_path()
  local p = os.tmpname()
  temp_files[#temp_files + 1] = p
  return p
end

local function write_file(path, content)
  local f = assert(io.open(path, "w"))
  f:write(content)
  f:close()
end

local function read_file(path)
  local f = assert(io.open(path, "r"))
  local s = f:read("a")
  f:close()
  return s
end

-- Runs fn while capturing print() output and stderr messages from main.lua.
local function capture(fn)
  local out, errs = {}, {}
  local real_print, real_err = print, app.err
  print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    out[#out + 1] = table.concat(parts, "\t")
  end
  app.err = function(m) errs[#errs + 1] = m end
  local ok, result = pcall(fn)
  print, app.err = real_print, real_err
  if not ok then error(result, 0) end
  return result, table.concat(out, "\n"), table.concat(errs, "\n")
end

---------------------------------------------------------------------------
-- Suite
---------------------------------------------------------------------------

function M.run()
  local passed, failed = 0, 0

  local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then
      passed = passed + 1
      print("  PASS  " .. name)
    else
      failed = failed + 1
      print("  FAIL  " .. name)
      print("        " .. tostring(err))
    end
  end

  print("Galaxy Redeemer test suite")
  print(string.rep("-", 60))

  -- Mode 3 -----------------------------------------------------------------

  test("mode 3: valid three-word codes", function()
    local r = expect_code("New code: ALPHA BETA GAMMA", "3", "ALPHA BETA GAMMA")
    eq(r.mode, "3", "mode")
    eq(r.format, "three-word", "format")
    expect_code("Code: sun moon star", "3", "SUN MOON STAR")
    expect_code("Redeem code: Fire Water Earth!", "3", "FIRE WATER EARTH")
    expect_code("Redeem: Red Green Blue", "3", "RED GREEN BLUE")
    expect_code("**Code:** ALPHA BETA GAMMA", "3", "ALPHA BETA GAMMA")
    expect_code("Code: ICE-CREAM TOP HAT", "3", "ICE-CREAM TOP HAT")
    expect_code("Hello everyone!\nNew code: ALPHA BETA GAMMA\nEnjoy your rewards", "3", "ALPHA BETA GAMMA")
  end)

  test("mode 3: invalid word counts are rejected", function()
    expect_reason("Code: ALPHA BETA", "3", "invalid_word_count")
    expect_reason("Code: ALPHA", "3", "invalid_word_count")
    expect_reason("Code: ALPHA BETA GAMMA DELTA", "3", "invalid_word_count")
    expect_reason("Code:", "3", "invalid_word_count")
    expect_reason("Code: ALPHA, BETA, GAMMA", "3", "invalid_word_count")
  end)

  test("mode 3: words must be letters", function()
    expect_reason("Code: ALPHA BETA 123", "3", "invalid_words")
    expect_reason("Code: ALPHA BE7A GAMMA", "3", "invalid_words")
    expect_reason("Code: 1234", "3", "invalid_word_count")
  end)

  -- Mode 4 -----------------------------------------------------------------

  test("mode 4: valid four-digit codes", function()
    local r = expect_code("Code: 1234", "4", "1234")
    eq(r.mode, "4", "mode")
    eq(r.format, "four-digit", "format")
    expect_code("New code 4821!", "4", "4821", { prefixes = { "new code" } })
    expect_code("New code: 4821!", "4", "4821")
    expect_code("Use code: 7777 before it expires", "4", "7777")
    expect_code("**Code:** `9081`", "4", "9081")
    expect_code("Server restart soon\nCode: 5150", "4", "5150")
  end)

  test("mode 4: leading zeros are preserved", function()
    local r = expect_code("Code: 0042", "4", "0042")
    eq(type(r.code), "string", "type")
    eq(#r.code, 4, "length")
    expect_code("Code: 0000", "4", "0000")
    expect_code("Code: 0001", "4", "0001")
    expect_code("Code: 0999", "4", "0999")
  end)

  test("mode 4: invalid digit counts are rejected", function()
    expect_reason("Code: 123", "4", "invalid_digit_count")
    expect_reason("Code: 12", "4", "invalid_digit_count")
    expect_reason("Code: 12345", "4", "invalid_digit_count")
    expect_reason("Code: 00042", "4", "invalid_digit_count")
    expect_reason("Code: 00 42", "4", "invalid_digit_count")
  end)

  test("mode 4: non-numeric text is rejected", function()
    expect_reason("Code: 12A4", "4", "no_digits")
    expect_reason("Code: ALPHA BETA GAMMA", "4", "no_digits")
    expect_reason("Code:", "4", "no_digits")
  end)

  -- Auto mode and mode handling -------------------------------------------

  test("auto mode identifies the format", function()
    local r4 = expect_code("Code: 0042", "auto", "0042")
    eq(r4.format, "four-digit", "format")
    local r3 = expect_code("Code: Alpha Beta Gamma", "auto", "ALPHA BETA GAMMA")
    eq(r3.format, "three-word", "format")
    expect_reason("Code: 12345", "auto", "invalid_digit_count")
    expect_reason("Code: Alpha Beta", "auto", "invalid_word_count")
    expect_reason("Welcome to the server", "auto", "no_prefix")
  end)

  test("default mode comes from the configuration", function()
    local r = detector.detect("Code: 0042", nil, base_config.with({ default_mode = "3" }))
    eq(r.ok, false, "ok")
    eq(r.reason, "invalid_word_count", "reason")
    eq(detector.detect("Code: 0042", nil, base_config.with({ default_mode = "4" })).code, "0042", "code")
  end)

  test("invalid and numeric modes", function()
    expect_reason("Code: 1234", "5", "invalid_mode")
    expect_reason("Code: 1234", "words", "invalid_mode")
    expect_code("Code: 1234", 4, "1234")
    expect_code("Code: A B C", 3, "A B C")
    eq(detector.is_valid_mode("auto"), true, "auto")
    eq(detector.is_valid_mode("7"), false, "7")
  end)

  -- Empty / unrelated / formatting ----------------------------------------

  test("empty and non-string input is handled safely", function()
    expect_reason("", "auto", "empty_input")
    expect_reason("   ", "auto", "empty_input")
    expect_reason("\n\t \r\n", "3", "empty_input")
    expect_reason(nil, "auto", "invalid_input")
    expect_reason(42, "4", "invalid_input")
    expect_reason({}, "3", "invalid_input")
    expect_reason(true, "auto", "invalid_input")
  end)

  test("unrelated announcement text is ignored", function()
    expect_reason("Welcome to the server! Event starts at 5pm.", "auto", "no_prefix")
    expect_reason("Maintenance in 10 minutes", "4", "no_prefix")
    expect_reason("Update 1.2.3 released, 1234 players online", "auto", "no_prefix")
    expect_reason("barcode: 1234", "4", "no_prefix")
    expect_reason("Code of conduct: be kind to each other", "3", "no_prefix")
    expect_reason("ALPHA BETA GAMMA", "3", "no_prefix")
    expect_reason("1234", "4", "no_prefix")
  end)

  test("random and malformed text never errors", function()
    local samples = { "!!!", "::::", "code:", "Code: ::: ---", string.rep("x", 10000),
      "\0\1\2", "Code: \226\130\172\226\130\172", "CODE:CODE:CODE:", "code: code: code:" }
    for _, s in ipairs(samples) do
      local r = detect(s, "auto")
      eq(type(r), "table", "result type")
      eq(type(r.ok), "boolean", "ok flag")
    end
  end)

  test("capitalization and spacing are normalized", function()
    expect_code("nEw CoDe:    aLpHa    bEtA\tgAmMa   ", "3", "ALPHA BETA GAMMA")
    expect_code("NEW   CODE:ALPHA BETA GAMMA", "3", "ALPHA BETA GAMMA")
    expect_code("   code:\talpha\u{00A0}beta  gamma  ", "3", "ALPHA BETA GAMMA")
    expect_code("CODE:\t 0042  ", "4", "0042")
    expect_code("cOdE:0042", "4", "0042")
    expect_reason("Code:\r\n0042", "4", "no_digits") -- a code must be on the prefix line
  end)

  -- Configuration ----------------------------------------------------------

  test("custom prefixes work without touching the detector", function()
    local o = { prefixes = { "promo:" } }
    expect_code("Promo: ALPHA BETA GAMMA", "3", "ALPHA BETA GAMMA", o)
    expect_reason("Code: ALPHA BETA GAMMA", "3", "no_prefix", o)
    expect_code("PROMO    :  ALPHA BETA GAMMA", "3", "ALPHA BETA GAMMA", { prefixes = { "promo :" } })
  end)

  test("config.with returns independent copies", function()
    local c = base_config.with({ default_mode = "3" })
    c.prefixes[1] = "changed:"
    eq(base_config.prefixes[1], "new code:", "shared prefix list untouched")
    eq(base_config.default_mode, "auto", "shared default untouched")
    eq(c.default_mode, "3", "override applied")
    eq(c.with, nil, "functions are not copied")
  end)

  test("require_prefix = false accepts bare codes", function()
    local o = { require_prefix = false }
    expect_code("alpha  beta gamma", "3", "ALPHA BETA GAMMA", o)
    expect_code("0042", "4", "0042", o)
    expect_code("0042", "auto", "0042", o)
    expect_code("  Alpha Beta Gamma!  ", "auto", "ALPHA BETA GAMMA", o)
    expect_reason("hello 1234", "4", "no_code", o)
    expect_reason("12345", "4", "invalid_digit_count", o)
    expect_reason("Alpha Beta", "3", "invalid_word_count", o)
    expect_reason("Alpha Beta 7", "3", "no_code", o)
    expect_reason("", "3", "empty_input", o)
    expect_reason("0042", "4", "no_prefix")
  end)

  test("invalid configuration is reported, not thrown", function()
    expect_reason("Code: 1234", "4", "invalid_config", { prefixes = {} })
    expect_reason("Code: 1234", "4", "invalid_config", { prefixes = { "" } })
    expect_reason("Code: 1234", "4", "invalid_config", { prefixes = { 5 } })
    expect_reason("Code: 1234", "4", "invalid_config", { prefixes = "code:" })
    expect_reason("Code: 1234", "4", "invalid_config", { require_prefix = "yes" })
    eq(detector.detect("Code: 1234", "4", "nope").reason, "invalid_config", "non-table config")
  end)

  -- History ----------------------------------------------------------------

  test("history: duplicates are rejected", function()
    local h = assert(History.new(nil))
    eq(h:add("ALPHA BETA GAMMA", "three-word"), "added", "first add")
    eq(h:add("ALPHA BETA GAMMA", "three-word"), "duplicate", "second add")
    eq(h:add("0042", "four-digit"), "added", "other code")
    eq(h:add("0042", "four-digit"), "duplicate", "other duplicate")
    eq(h:count(), 2, "count")
    truthy(h:has("0042"), "has 0042")
    eq(h:has("0043"), false, "has 0043")
  end)

  test("history: rejects invalid codes", function()
    local h = assert(History.new(nil))
    eq(select(1, h:add("", "x")), nil, "empty")
    eq(select(1, h:add(nil, "x")), nil, "nil")
    eq(select(1, h:add(1234, "x")), nil, "number")
    eq(select(1, h:add("A\tB", "x")), nil, "tab")
    eq(select(1, h:add("A\nB", "x")), nil, "newline")
    eq(h:count(), 0, "nothing stored")
    local bad, err = History.new(42)
    eq(bad, nil, "bad path")
    truthy(err, "error message")
  end)

  test("history: saved to disk and reloaded, leading zeros intact", function()
    local path = temp_path()
    local h = assert(History.new(path))
    assert(h:load())
    eq(h:add("0042", "four-digit"), "added", "add 0042")
    eq(h:add("ALPHA BETA GAMMA", "three-word"), "added", "add words")

    local h2 = assert(History.new(path))
    assert(h2:load())
    eq(h2:count(), 2, "reloaded count")
    truthy(h2:has("0042"), "has 0042")
    truthy(h2:has("ALPHA BETA GAMMA"), "has words")
    eq(h2:add("0042", "four-digit"), "duplicate", "duplicate after reload")
    local list = h2:list()
    eq(list[1].code, "0042", "order")
    eq(list[1].format, "four-digit", "format")
    truthy(list[1].time:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%dZ$"), "timestamp format")
    list[1].code = "changed"
    eq(h2:list()[1].code, "0042", "list returns copies")
  end)

  test("history: missing file is an empty history and is created on first add", function()
    local path = temp_path()
    os.remove(path)
    local h = assert(History.new(path))
    assert(h:load())
    eq(h:count(), 0, "empty")
    eq(h:add("1234", "four-digit"), "added", "add")
    truthy(read_file(path):find("1234", 1, true), "file written")
  end)

  test("history: malformed and comment lines are skipped safely", function()
    local path = temp_path()
    write_file(path, table.concat({
      "# comment",
      "",
      "2026-01-01T00:00:00Z\tfour-digit\t0042",
      "garbage line without tabs",
      "only\ttwo",
      "2026-01-01T00:00:01Z\tthree-word\tALPHA BETA GAMMA\r",
      "2026-01-01T00:00:02Z\tfour-digit\t0042",
    }, "\n") .. "\n")
    local h = assert(History.new(path))
    assert(h:load())
    eq(h:count(), 2, "valid unique entries")
    eq(h.skipped, 2, "skipped lines")
    truthy(h:has("ALPHA BETA GAMMA"), "CRLF line parsed")
  end)

  test("history: write failures are reported without losing state", function()
    local h = assert(History.new("/nonexistent-dir-galaxy/history.txt"))
    assert(h:load())
    local state, err = h:add("1234", "four-digit")
    eq(state, nil, "state")
    truthy(err and err:find("cannot write", 1, true), "error text")
    eq(h:count(), 0, "not remembered when not saved")
    eq(h:has("1234"), false, "not remembered")
  end)

  test("history: clear empties memory and file", function()
    local path = temp_path()
    local h = assert(History.new(path))
    assert(h:load())
    h:add("1234", "four-digit")
    assert(h:clear())
    eq(h:count(), 0, "count")
    eq(read_file(path), "", "file")
    eq(h:add("1234", "four-digit"), "added", "can add again")
  end)

  -- Integration ------------------------------------------------------------

  test("process: detects, records, and rejects duplicates across spelling variants", function()
    local ctx = { cfg = base_config.with({}), mode = "auto", history = assert(History.new(temp_path())) }
    local r = app.process("New code: ALPHA BETA GAMMA", ctx)
    eq(r.status, "new", "first")
    eq(r.code, "ALPHA BETA GAMMA", "code")
    eq(app.process("CODE:   alpha   beta   gamma", ctx).status, "duplicate", "variant is a duplicate")
    eq(app.process("Code: 0042", ctx).status, "new", "digits first")
    eq(app.process("code: 0042 (expires tonight)", ctx).status, "duplicate", "digits duplicate")
    eq(app.process("Code: 0043", ctx).status, "new", "different digits")
    eq(app.process("Hello there", ctx).status, "ignored", "unrelated")
    eq(app.process("", ctx).status, "ignored", "empty")
    eq(app.process(nil, ctx).status, "ignored", "nil")
    eq(app.process("Code: 123", ctx).status, "ignored", "bad digits")
    eq(ctx.history:count(), 3, "only valid codes stored")
  end)

  test("process: configuration errors are reported as errors", function()
    local ctx = { cfg = base_config.with({}), mode = "9", history = assert(History.new(nil)) }
    eq(app.process("Code: 1234", ctx).status, "error", "bad mode")
    ctx = { cfg = base_config.with({ prefixes = {} }), mode = "4", history = assert(History.new(nil)) }
    eq(app.process("Code: 1234", ctx).status, "error", "bad config")
    ctx = { cfg = base_config.with({}), mode = "4", history = assert(History.new("/nonexistent-dir-galaxy/h.txt")) }
    local r = app.process("Code: 1234", ctx)
    eq(r.status, "error", "write failure")
    truthy(r.message:find("cannot write", 1, true), "message")
  end)

  test("format_status produces readable lines", function()
    truthy(app.format_status({ status = "new", format = "four-digit", code = "0042" }):find("[NEW]", 1, true), "new")
    truthy(app.format_status({ status = "duplicate", format = "four-digit", code = "0042", time = "T" }):find("[DUPLICATE]", 1, true), "dup")
    truthy(app.format_status({ status = "ignored", message = "x" }):find("[IGNORED]", 1, true), "ignored")
    truthy(app.format_status({ status = "error", message = "x" }):find("[ERROR]", 1, true), "error")
  end)

  test("command line: --text detects once, then reports a duplicate", function()
    local hist = temp_path()
    local code, out = capture(function()
      return app.main({ "--text", "New code: ALPHA BETA GAMMA", "--history-file", hist })
    end)
    eq(code, 0, "exit code")
    truthy(out:find("[NEW]", 1, true), "NEW in output")
    truthy(out:find("ALPHA BETA GAMMA", 1, true), "code in output")
    code, out = capture(function()
      return app.main({ "--history-file=" .. hist, "New code: ALPHA BETA GAMMA" })
    end)
    eq(code, 0, "exit code")
    truthy(out:find("[DUPLICATE]", 1, true), "DUPLICATE in output")
    truthy(read_file(hist):find("ALPHA BETA GAMMA", 1, true), "persisted")
  end)

  test("command line: --mode restricts detection", function()
    local hist = temp_path()
    local _, out = capture(function()
      return app.main({ "--mode", "4", "--text", "Code: ALPHA BETA GAMMA", "--history-file", hist })
    end)
    truthy(out:find("[IGNORED]", 1, true), "ignored in mode 4")
    _, out = capture(function()
      return app.main({ "--mode", "3", "--text", "Code: 0042", "--history-file", hist })
    end)
    truthy(out:find("[IGNORED]", 1, true), "ignored in mode 3")
    _, out = capture(function()
      return app.main({ "-m", "4", "-t", "Code: 0042", "--history-file", hist })
    end)
    truthy(out:find("0042", 1, true) and out:find("[NEW]", 1, true), "accepted in mode 4")
  end)

  test("command line: --bare accepts a message that is only a code", function()
    local hist = temp_path()
    local _, out = capture(function()
      return app.main({ "--bare", "--text", "0042", "--history-file", hist })
    end)
    truthy(out:find("[NEW]", 1, true), "bare code accepted")
    _, out = capture(function()
      return app.main({ "--text", "0043", "--history-file", hist })
    end)
    truthy(out:find("[IGNORED]", 1, true), "bare code ignored by default")
  end)

  test("command line: --file processes every line and prints a summary", function()
    local hist, input = temp_path(), temp_path()
    write_file(input, table.concat({
      "Welcome everybody!",
      "",
      "New code: ALPHA BETA GAMMA",
      "Code: 0042",
      "code: alpha beta gamma",
      "Code: 12345",
    }, "\n") .. "\n")
    local code, out = capture(function()
      return app.main({ "--file", input, "--history-file", hist })
    end)
    eq(code, 0, "exit code")
    truthy(out:find("Summary: 2 new, 1 duplicate, 2 ignored, 0 error(s).", 1, true), "summary: " .. out)
  end)

  test("command line: missing input file is an error", function()
    local code, _, errs = capture(function()
      return app.main({ "--file", "/no/such/file.txt", "--history-file", temp_path() })
    end)
    eq(code, 1, "exit code")
    truthy(errs:find("cannot open", 1, true), "message")
  end)

  test("command line: --show-history and --clear-history", function()
    local hist = temp_path()
    capture(function() return app.main({ "--text", "Code: 0042", "--history-file", hist }) end)
    local code, out = capture(function() return app.main({ "--show-history", "--history-file", hist }) end)
    eq(code, 0, "exit code")
    truthy(out:find("0042", 1, true), "history lists the code")
    code, out = capture(function() return app.main({ "--clear-history", "--history-file", hist }) end)
    eq(code, 0, "exit code")
    truthy(out:find("History cleared", 1, true), "cleared")
    _, out = capture(function() return app.main({ "--show-history", "--history-file", hist }) end)
    truthy(out:find("History is empty", 1, true), "empty afterwards")
  end)

  test("command line: usage errors return exit code 2", function()
    local code, _, errs = capture(function() return app.main({ "--bogus" }) end)
    eq(code, 2, "unknown option")
    truthy(errs:find("unknown option", 1, true), "message")
    eq((capture(function() return app.main({ "--mode" }) end)), 2, "missing value")
    eq((capture(function() return app.main({ "--mode", "7", "--text", "x" }) end)), 2, "bad mode")
    eq((capture(function() return app.main({ "--help=1" }) end)), 2, "flag with value")
    local c, out = capture(function() return app.main({ "--help" }) end)
    eq(c, 0, "help exit code")
    truthy(out:find("Usage:", 1, true), "usage text printed")
  end)

  test("command line: warns about malformed history lines", function()
    local hist = temp_path()
    write_file(hist, "not a valid line\n")
    local code, _, errs = capture(function()
      return app.main({ "--show-history", "--history-file", hist })
    end)
    eq(code, 0, "exit code")
    truthy(errs:find("skipped 1 malformed", 1, true), "warning")
  end)

  test("shipped configuration is valid and consistent", function()
    eq(detector.is_valid_mode(base_config.default_mode), true, "default_mode")
    eq(type(base_config.history_path), "string", "history_path")
    eq(type(base_config.require_prefix), "boolean", "require_prefix")
    eq(type(base_config.max_history_display), "number", "max_history_display")
    -- every shipped prefix must actually be usable
    for _, p in ipairs(base_config.prefixes) do
      expect_code(p .. " ALPHA BETA GAMMA", "3", "ALPHA BETA GAMMA")
      expect_code(p .. " 0042", "4", "0042")
    end
  end)

  -- Cleanup and summary -----------------------------------------------------

  for _, p in ipairs(temp_files) do os.remove(p) end

  print(string.rep("-", 60))
  print(string.format("Result: %d passed, %d failed, %d total", passed, failed, passed + failed))
  if failed == 0 then
    print("ALL TESTS PASSED")
  else
    print("TESTS FAILED")
  end
  return failed
end

-- Run immediately when this file is executed directly.
local script = (arg and arg[0]) or ""
if script:match("run%.lua$") then
  os.exit(M.run() == 0 and 0 or 1, true)
end

return M
