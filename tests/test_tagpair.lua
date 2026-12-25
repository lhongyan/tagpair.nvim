local root = os.getenv("TAGPAIR_ROOT") or "."
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path
vim.opt.runtimepath:prepend(root)

local lexer = require("tagpair.lexer")

local passed, failed = 0, {}
local function test(name, fn)
  local ok, err = xpcall(fn, debug.traceback)
  if ok then
    passed = passed + 1
    io.stdout:write("ok - " .. name .. "\n")
  else
    failed[#failed + 1] = name .. "\n" .. tostring(err)
    io.stdout:write("FAIL - " .. name .. "\n")
  end
end

local function eq(expected, actual, msg)
  if not vim.deep_equal(expected, actual) then
    error((msg or "not equal") .. "\nexpected: " .. vim.inspect(expected) .. "\nactual:   " .. vim.inspect(actual), 2)
  end
end

local function truthy(v, msg)
  if not v then error(msg or "expected truthy", 2) end
  return v
end

local function make_buf(lines, ft)
  vim.cmd("enew!")
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.bo.filetype = ft or "xml"
  return vim.api.nvim_get_current_buf()
end

test("lexer: 基本 open/close 扫描与配对", function()
  local b = make_buf({ "<project>", "  <modelVersion>1</modelVersion>", "</project>" })
  local tokens, pairs = lexer.scan(b)
  eq(4, #tokens)
  eq({ "open", "open", "close", "close" }, { tokens[1].kind, tokens[2].kind, tokens[3].kind, tokens[4].kind })
  eq(4, pairs[1])
  eq(1, pairs[4])
  eq(3, pairs[2])
  eq(2, pairs[3])
  eq("modelVersion", tokens[2].name)
  eq(1, tokens[2].name_srow)
  eq(3, tokens[2].name_scol)
  eq(15, tokens[2].name_ecol)
end)

test("lexer: in_name 与 in_tag 判定", function()
  local b = make_buf({ '<root attr="a>b">' })
  local tokens = lexer.scan(b)
  eq(1, #tokens)
  local tok = tokens[1]
  eq("root", tok.name)
  eq(1, tok.name_scol)
  eq(5, tok.name_ecol)
  truthy(lexer.in_name(tok, 1, 2))
  truthy(not lexer.in_name(tok, 1, 6))
  truthy(lexer.in_tag(tok, 1, 12))
end)

test("lexer: 掩码忽略注释、CDATA、PI、DOCTYPE", function()
  local b = make_buf({
    '<?xml version="1.0"?>',
    '<!DOCTYPE root>',
    '<!-- <fake><nested></nested> -->',
    '<root>',
    '<![CDATA[<fake2>x</fake2>]]>',
    '</root>',
  })
  local tokens, pairs = lexer.scan(b)
  eq(2, #tokens)
  eq("root", tokens[1].name)
  eq(2, pairs[1])
end)

test("lexer: 自闭合标签与同名嵌套配对", function()
  local b = make_buf({
    "<item>",
    "  <item>inner</item>",
    "  <item/>",
    "</item>",
  })
  local tokens, pairs = lexer.scan(b)
  eq(5, #tokens)
  eq("selfclose", tokens[4].kind)
  eq(5, pairs[1])
  eq(1, pairs[5])
  eq(3, pairs[2])
  eq(2, pairs[3])
  eq(nil, pairs[4])
end)

test("lexer: 连字符、冒号标签名与跨行标签", function()
  local b = make_buf({
    "<ns:maven-compiler-plugin>",
    "  <configuration",
    '    encoding="UTF-8">',
    "  </configuration>",
    "</ns:maven-compiler-plugin>",
  })
  local tokens, pairs = lexer.scan(b)
  eq(4, #tokens)
  eq(4, pairs[1])
  eq(1, pairs[4])
  eq(3, pairs[2])
  eq(2, pairs[3])
  eq("configuration", tokens[2].name)
  eq(2, tokens[2].tag_erow)
  truthy(lexer.in_tag(tokens[2], 3, 8))
end)

test("lexer: 改名中途的不匹配状态也能配对", function()
  local b = make_buf({ "<artifactId>1</modelVersion>" })
  local tokens, pairs = lexer.scan(b)
  eq(2, #tokens)
  eq(2, pairs[1])
end)

local tagpair = require("tagpair")
tagpair.setup({})

local function type_keys(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "x", false)
end

-- 无头单 Lua 上下文内模拟真实交互中普通模式命令之间的撤销块边界
local function break_undo()
  local ul = vim.bo.undolevels
  vim.bo.undolevels = ul
end

test("auto: 改开标签后 Esc 自动同步闭标签", function()
  make_buf({ "<project>", "  <modelVersion>1</modelVersion>", "</project>" })
  vim.api.nvim_win_set_cursor(0, { 2, 6 })
  type_keys("ciwartifactId<Esc>")
  eq({ "<project>", "  <artifactId>1</artifactId>", "</project>" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
end)

test("auto: 改闭标签后 Esc 自动同步开标签", function()
  make_buf({ "<project>", "  <modelVersion>1</modelVersion>", "</project>" })
  local line = vim.api.nvim_buf_get_lines(0, 1, 2, false)[1]
  local close_name_col = assert(line:find("</modelVersion>", 1, true)) + 1
  vim.api.nvim_win_set_cursor(0, { 2, close_name_col })
  type_keys("ciwartifactId<Esc>")
  eq({ "<project>", "  <artifactId>1</artifactId>", "</project>" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
end)

test("auto: 连字符与命名空间标签完整同步", function()
  make_buf({ "<ns:project>", "  <maven-compiler-plugin>x</maven-compiler-plugin>", "</ns:project>" })
  vim.api.nvim_win_set_cursor(0, { 2, 3 }) -- 开标签名首字母 m 处（0-based col 3）
  type_keys("ct>spring-boot-plugin<Esc>")
  eq("<ns:project>\n  <spring-boot-plugin>x</spring-boot-plugin>\n</ns:project>", table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n"))
end)

test("auto: 同名嵌套只改光标所在那一对", function()
  make_buf({ "<item>", "  <item>x</item>", "</item>" })
  vim.api.nvim_win_set_cursor(0, { 2, 5 })
  type_keys("ciwentry<Esc>")
  eq({ "<item>", "  <entry>x</entry>", "</item>" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
end)

test("auto: 改正文或属性区后 Esc 不触发同步", function()
  make_buf({ '<root id="a">', "  hello", "</root>" })
  vim.api.nvim_win_set_cursor(0, { 2, 4 })
  type_keys("ciwworld<Esc>")
  local line1 = vim.api.nvim_buf_get_lines(0, 0, 1, false)[1]
  local attr_col = assert(line1:find('"a"', 1, true))
  vim.api.nvim_win_set_cursor(0, { 1, attr_col })
  type_keys("ciwb<Esc>")
  eq({ '<root id="b">', "  world", "</root>" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
end)

test("auto: 孤立标签 Esc 不报错", function()
  make_buf({ "<orphan>" })
  vim.api.nvim_win_set_cursor(0, { 1, 2 })
  type_keys("ciwfoo<Esc>")
  eq({ "<foo>" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
end)

test("manual: grn 快捷键与手动 rename 两端同改、非法输入忽略", function()
  make_buf({ "<root><child attr=\"1\">x</child></root>" })
  local input_args, next_input = nil, "newName"
  local orig_input = vim.ui.input
  vim.ui.input = function(opts, cb)
    input_args = opts
    cb(next_input)
  end

  local attr_pos = vim.api.nvim_get_current_line():find("attr", 1, true) - 1
  vim.api.nvim_win_set_cursor(0, { 1, attr_pos })
  type_keys("grn")
  eq("Tag name: ", input_args.prompt)
  eq("child", input_args.default)
  eq('<root><newName attr="1">x</newName></root>', vim.api.nvim_get_current_line())

  local notifies = 0
  local orig_notify = vim.notify
  vim.notify = function() notifies = notifies + 1 end
  next_input = "9bad name"
  tagpair.rename(0)
  vim.notify = orig_notify
  eq('<root><newName attr="1">x</newName></root>', vim.api.nvim_get_current_line())
  truthy(notifies >= 1)

  vim.ui.input = function(_, cb) cb(nil) end
  tagpair.rename(0)
  vim.ui.input = orig_input
  eq('<root><newName attr="1">x</newName></root>', vim.api.nvim_get_current_line())
end)

test("undo: 手动重命名一次 u 同时恢复两端且不动更早编辑", function()
  make_buf({ "<div>", "  hello", "</div>" })
  break_undo()
  vim.api.nvim_win_set_cursor(0, { 2, 8 })
  type_keys("A world<Esc>")
  break_undo()
  vim.api.nvim_win_set_cursor(0, { 1, 2 })
  local orig_input = vim.ui.input
  vim.ui.input = function(_, cb) cb("section") end
  tagpair.rename(0)
  vim.ui.input = orig_input
  eq({ "<section>", "  hello world", "</section>" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
  vim.cmd("normal! u")
  eq({ "<div>", "  hello world", "</div>" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
end)

test("cursor: 同行相邻标签 <a>hi</a> 改闭标签后光标保持在名字内", function()
  make_buf({ "<a>hi</a>" })
  vim.api.nvim_win_set_cursor(0, { 1, 7 })
  type_keys("ciwlonger<Esc>")
  eq({ "<longer>hi</longer>" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
  local pos = vim.api.nvim_win_get_cursor(0)
  local ch = vim.api.nvim_get_current_line():sub(pos[2] + 1, pos[2] + 1)
  eq("r", ch, "cursor col=" .. pos[2])
end)

test("expand: <a>|</a> 回车展开三行、光标在中间缩进处且一次 u 撤销", function()
  local mod = require("tagpair")
  mod.setup({ expand_cr = true })
  local b = make_buf({ "<a></a>" })
  vim.bo[b].shiftwidth = 4
  vim.bo[b].expandtab = true
  break_undo()
  vim.api.nvim_win_set_cursor(0, { 1, 3 })
  type_keys("i<CR><Esc>")
  eq({ "<a>", "    ", "</a>" }, vim.api.nvim_buf_get_lines(b, 0, -1, false))
  break_undo()
  vim.cmd("normal! u")
  eq({ "<a></a>" }, vim.api.nvim_buf_get_lines(b, 0, -1, false))
end)

test("expand: 中间行输入文本后落在缩进之后", function()
  make_buf({ "<root>", "  <a></a>", "</root>" })
  vim.bo.shiftwidth = 2
  vim.bo.expandtab = true
  vim.api.nvim_win_set_cursor(0, { 2, 5 })
  type_keys("i<CR>hi<Esc>")
  eq({ "<root>", "  <a>", "    hi", "  </a>", "</root>" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
end)

test("expand: 嵌套时展开光标所在的内层标签，属性内 > 不影响判定", function()
  local expand = require("tagpair.expand")
  make_buf({ '<root><a title="1>0"><b></b></a></root>' })
  vim.bo.shiftwidth = 4
  vim.bo.expandtab = true
  local line = vim.api.nvim_get_current_line()
  local s = assert(line:find("<b>", 1, true))
  vim.api.nvim_win_set_cursor(0, { 1, s + 2 })
  truthy(expand.expand_at(0))
  eq({
    '<root><a title="1>0"><b>',
    "    ",
    '</b></a></root>',
  }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
end)

test("expand: 非空白间隙或标签名/属性内不触发展开并走普通回车", function()
  local expand = require("tagpair.expand")
  make_buf({ "<a>hel</a>" })
  vim.bo.shiftwidth = 4
  vim.bo.expandtab = true
  vim.bo.indentexpr = ""
  vim.api.nvim_win_set_cursor(0, { 1, 5 })
  truthy(not expand.expand_at(0))

  vim.api.nvim_win_set_cursor(0, { 1, 1 })
  truthy(not expand.expand_at(0))

  vim.api.nvim_win_set_cursor(0, { 1, 5 })
  type_keys("i<CR><Esc>")
  eq({ "<a>he", "l</a>" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
end)

test("expand: expand_cr=false 不绑定 buffer 局部 <CR>", function()
  local mod = require("tagpair")
  mod.setup({ expand_cr = false })
  make_buf({ "<a></a>" })
  for _, m in ipairs(vim.api.nvim_buf_get_keymap(0, "i")) do
    if m.lhs == "<CR>" then error("buffer <CR> should not be mapped when expand_cr=false") end
  end
  mod.setup({ expand_cr = true })
end)

test("opts: keymap=false 不绑定 grn，auto_sync=false 不自动同步（放最后）", function()
  local mod = require("tagpair")
  mod.setup({ keymap = false, auto_sync = false, expand_cr = false })
  make_buf({ "<div>x</div>" })
  local maps = vim.api.nvim_buf_get_keymap(0, "n")
  for _, m in ipairs(maps) do
    if m.lhs == "grn" then error("grn should not be mapped when keymap=false") end
  end
  vim.api.nvim_win_set_cursor(0, { 1, 2 })
  type_keys("ciwspan<Esc>")
  eq({ "<span>x</div>" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
end)

io.stdout:write(string.format("tagpair summary: %d passed, %d failed\n", passed, #failed))
for _, f in ipairs(failed) do io.stdout:write(f .. "\n") end
io.stdout:flush()
os.exit(#failed > 0 and 1 or 0, true)
