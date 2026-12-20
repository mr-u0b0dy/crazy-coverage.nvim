-- Headless test runner for quick manual testing
-- Run with: nvim --headless -u NONE -c "lua dofile('test/run_all.lua')" +cq

local cwd = vim.fn.getcwd()
package.path = package.path .. ';' .. cwd .. '/lua/?.lua;' .. cwd .. '/lua/?/init.lua;' .. cwd .. '/lua/?/?.lua'

local parser = require('crazy-coverage.parser')
local utils = require('crazy-coverage.utils')

print("=" .. string.rep("=", 58))
print("crazy-coverage.nvim - Quick Test Suite")
print("=" .. string.rep("=", 58))

-- Test counters
local passed, failed = 0, 0

local function test(name, fn)
  if pcall(fn) then
    passed = passed + 1
    print("✓ " .. name)
  else
    failed = failed + 1
    print("✗ " .. name)
  end
end

-- 1. Format Detection
print("\n[Format Detection]")
test("Detect LCOV", function()
  assert(utils.detect_format("coverage.lcov") == "lcov")
end)
test("Detect LLVM JSON", function()
  assert(utils.detect_format("coverage.json") == "llvm_json")
end)
test("Detect Cobertura", function()
  assert(utils.detect_format("coverage.xml") == "cobertura")
end)
test("Detect Python .coverage", function()
  assert(utils.detect_format(".coverage") == "python_coverage")
end)
test("Detect Python coverage JSON", function()
  local tmp = "/tmp/crazy-coverage-python-json-" .. tostring(os.time()) .. ".json"
  local file = io.open(tmp, "w")
  assert(file)
  file:write([=[{"meta":{"format":3},"files":{"src/main.py":{"executed_lines":[1],"missing_lines":[2]}}}]=])
  file:close()
  assert(utils.detect_format(tmp) == "python_coverage")
  os.remove(tmp)
end)
test("Detect GCOV", function()
  assert(utils.detect_format("file.gcda") == "gcov")
end)

-- 2. Path Normalization
print("\n[Path Normalization]")
test("Normalize absolute path", function()
  local result = utils.normalize_path("/home/user/project/main.c")
  assert(result and result:match("^/") and result:match("main%.c$"))
end)
test("Resolve .. segments", function()
  local result = utils.normalize_path("/home/user/project/build/../main.c")
  assert(result == "/home/user/project/main.c")
end)
test("Handle empty path", function()
  assert(utils.normalize_path("") == nil)
end)
test("Handle nil path", function()
  assert(utils.normalize_path(nil) == nil)
end)

-- 3. Parser Error Handling
print("\n[Parser Error Handling]")
test("Reject nil file path", function()
  local data, err = parser.parse(nil)
  assert(data == nil and err ~= nil)
end)
test("Reject empty file path", function()
  local data, err = parser.parse("")
  assert(data == nil and err ~= nil)
end)
test("Handle non-existent file", function()
  local data = parser.parse("/nonexistent/file.lcov")
  assert(data == nil or (data and next(data) == nil))
end)

-- 4. Buffer Matching
print("\n[Buffer Matching]")
test("Handle nil buffer path", function()
  local result = utils.get_buffer_by_path(nil)
  assert(result == nil)
end)
test("Handle empty buffer path", function()
  local result = utils.get_buffer_by_path("")
  assert(result == nil)
end)

-- 5. Sign Text Formatting (hit count display validation)
print("\n[Sign Text Formatting]")
local renderer = require('crazy-coverage.renderer')
local fmt = renderer._format_sign_text

test("nil input returns nil", function()
  assert(fmt(nil) == nil)
end)
test("empty string returns nil", function()
  assert(fmt("") == nil)
end)
test("single digit passes through", function()
  assert(fmt("5") == "5")
end)
test("two digits pass through", function()
  assert(fmt("42") == "42")
end)
test("100 abbreviates to 1+", function()
  assert(fmt("100") == "1+")
end)
test("123 abbreviates to 1+", function()
  assert(fmt("123") == "1+")
end)
test("999 abbreviates to 9+", function()
  assert(fmt("999") == "9+")
end)
test("1000 abbreviates to 1k", function()
  assert(fmt("1000") == "1k")
end)
test("5432 abbreviates to 5k", function()
  assert(fmt("5432") == "5k")
end)
test("9999 abbreviates to 9k", function()
  assert(fmt("9999") == "9k")
end)
test("10000 abbreviates to >9", function()
  assert(fmt("10000") == ">9")
end)
test("1000000 abbreviates to >9", function()
  assert(fmt("1000000") == ">9")
end)
test("all results are at most 2 display cells", function()
  local test_values = {0, 1, 9, 10, 50, 99, 100, 123, 456, 999,
    1000, 2500, 5000, 9999, 10000, 50000, 100000, 1000000}
  for _, v in ipairs(test_values) do
    local result = fmt(tostring(v))
    if result then
      assert(vim.fn.strdisplaywidth(result) <= 2,
        "value " .. v .. " produced sign text '" .. result .. "' wider than 2 cells")
    end
  end
end)

-- 6. Renderer Display Modes
print("\n[Renderer Display Modes]")
test("Sign-column coverage defaults to disabled", function()
  local config = require('crazy-coverage.config')
  assert(config.get_config().show_coverage_in_sign_column == false)
end)
test("Sign-column coverage mode disables line highlights", function()
  local config = require('crazy-coverage.config')
  local renderer = require('crazy-coverage.renderer')

  local previous_config = config.get_config()
  config.set_config({
    show_coverage_in_sign_column = true,
    enable_line_hl = true,
    hit_count = {
      display = "eol",
      show_by_default = true,
      sign_text_format = function(hit_count)
        return tostring(hit_count)
      end,
    },
  })

  local buf = vim.api.nvim_create_buf(true, true)
  local file_path = cwd .. "/test/fixtures/sign-column-mode.lua"
  vim.api.nvim_buf_set_name(buf, file_path)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {"first line", "second line"})

  local ok, err = pcall(function()
    renderer.render_file(buf, {
      path = file_path,
      lines = {
        { line = 1, hits = 4 },
        { line = 2, hits = 0 },
      },
    })

    local marks = vim.api.nvim_buf_get_extmarks(buf, renderer.namespace, 0, -1, { details = true })
    assert(#marks == 2)

    local first = marks[1][4]
    assert(first.sign_text ~= nil)
    assert(first.sign_hl_group ~= nil)
    assert(first.line_hl_group == nil)
    assert(first.virt_text ~= nil)

    local second = marks[2][4]
    assert(second.sign_text ~= nil)
    assert(second.line_hl_group == nil)
  end)

  config.set_config(previous_config)
  vim.api.nvim_buf_delete(buf, { force = true })

  assert(ok, err)
end)

test("Hit-count sign uses sign highlight group in sign column", function()
  local config = require('crazy-coverage.config')
  local renderer = require('crazy-coverage.renderer')

  local previous_config = config.get_config()
  config.set_config({
    show_coverage_in_sign_column = false,
    enable_line_hl = true,
    hit_count = {
      display = "sign",
      show_by_default = true,
      sign_text_format = function(hit_count)
        return tostring(hit_count)
      end,
    },
  })

  local buf = vim.api.nvim_create_buf(true, true)
  local file_path = cwd .. "/test/fixtures/sign-hit-count.lua"
  vim.api.nvim_buf_set_name(buf, file_path)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {"first line"})

  local ok, err = pcall(function()
    renderer.render_file(buf, {
      path = file_path,
      lines = {
        { line = 1, hits = 4 },
      },
    })

    local marks = vim.api.nvim_buf_get_extmarks(buf, renderer.namespace, 0, -1, { details = true })
    assert(#marks == 1)

    local details = marks[1][4]
    local expected_sign_hl = config.covered_sign_hl or (config.covered_hl .. "Sign")
    assert(details.sign_text ~= nil)
    assert(details.sign_hl_group == expected_sign_hl)
    assert(details.sign_hl_group ~= config.covered_hl)
  end)

  config.set_config(previous_config)
  vim.api.nvim_buf_delete(buf, { force = true })

  assert(ok, err)
end)

test("Sign-column coverage default stays false across config merges", function()
  local config = require('crazy-coverage.config')

  local previous_config = config.get_config()
  local ok, err = pcall(function()
    config.set_config({
      show_coverage_in_sign_column = true,
    })
    assert(config.get_config().show_coverage_in_sign_column == true)

    config.set_config({
      hit_count = {
        display = "eol",
        show_by_default = true,
        sign_text_format = function(hit_count)
          return tostring(hit_count)
        end,
      },
    })

    assert(config.get_config().show_coverage_in_sign_column == false)
  end)

  config.set_config(previous_config)

  assert(ok, err)
end)

test("Config round-trip does not warn about internal sign highlight keys", function()
  local config = require('crazy-coverage.config')
  local previous_config = config.get_config()
  local original_notify = vim.notify
  local warnings = {}
  local ok, err = pcall(function()
    config.setup_highlights()
    vim.notify = function(msg, level)
      if level == vim.log.levels.WARN then
        warnings[#warnings + 1] = msg
      end
    end
    config.set_config(config.get_config())
  end)
  vim.notify = original_notify
  assert(ok, err)
  config.set_config(previous_config)
  assert(#warnings == 0, table.concat(warnings, "; "))
end)

-- 6. Actual File Parsing (if fixtures exist)
print("\n[File Parsing]")
test("Parse LCOV fixture", function()
  local data = parser.parse(cwd .. "/test/fixtures/sample_coverage.lcov")
  assert(type(data) == 'table')

  local file, info = next(data)
  assert(file and info and type(info.lines) == 'table')
end)
test("Parse JSON fixture", function()
  local data = parser.parse(cwd .. "/test/fixtures/sample_coverage.json")
  assert(type(data) == 'table')

  local file, info = next(data)
  assert(file and info and type(info.lines) == 'table')
end)
test("Parse XML fixture", function()
  local data = parser.parse(cwd .. "/test/fixtures/sample_coverage.xml")
  assert(type(data) == 'table')

  local file, info = next(data)
  assert(file and info and type(info.lines) == 'table')
end)
test("Parse Python coverage JSON fixture", function()
  local data = parser.parse(cwd .. "/test/fixtures/sample_coverage_python.json")
  assert(type(data) == 'table')

  local file, info = next(data)
  assert(file and info and type(info.lines) == 'table')
end)

-- Summary
print("\n" .. string.rep("=", 58))
print(string.format("Results: %d passed, %d failed", passed, failed))
print(string.rep("=", 58) .. "\n")

vim.cmd(failed == 0 and 'qall!' or 'cquit!')
