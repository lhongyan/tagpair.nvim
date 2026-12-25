local lexer = require("tagpair.lexer")
local sync = require("tagpair.sync")
local expand = require("tagpair.expand")

local M = {}

local defaults = {
  filetypes = { "xml" },
  keymap = "grn",
  auto_sync = true,
  expand_cr = true,
}

M.opts = vim.deepcopy(defaults)

local attached_groups = {}
local attached_keys = {}
local attached_cr = {}

local function clear_attached(bufnr)
  local gid = attached_groups[bufnr]
  if gid then
    pcall(vim.api.nvim_del_augroup_by_id, gid)
    attached_groups[bufnr] = nil
  end
  local lhs = attached_keys[bufnr]
  if lhs then
    pcall(vim.keymap.del, "n", lhs, { buffer = bufnr })
    attached_keys[bufnr] = nil
  end
  if attached_cr[bufnr] then
    pcall(vim.keymap.del, "i", "<CR>", { buffer = bufnr })
    attached_cr[bufnr] = nil
  end
end

local function clear_all_attached()
  local bufs = {}
  for bufnr in pairs(attached_groups) do
    bufs[#bufs + 1] = bufnr
  end
  for _, bufnr in ipairs(bufs) do
    clear_attached(bufnr)
  end
end

local function valid_name(name)
  return type(name) == "string" and name:match("^[%a_][%w%.%-_:]*$") ~= nil
end

local function resolve_bufnr(bufnr)
  if not bufnr or bufnr == 0 then
    return vim.api.nvim_get_current_buf()
  end
  return bufnr
end

function M.sync_at_cursor(bufnr)
  bufnr = resolve_bufnr(bufnr)
  if vim.api.nvim_get_current_buf() ~= bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  local pos = vim.api.nvim_win_get_cursor(0)
  local row1, col0 = pos[1], pos[2]
  local tokens, pairs_idx = lexer.scan(bufnr)
  for i, tok in ipairs(tokens) do
    if lexer.in_name(tok, row1, col0) then
      local pidx = pairs_idx[i]
      if pidx then
        return sync.sync_pair(bufnr, tok, tokens[pidx], tok.name, true)
      end
      return false
    end
  end
  return false
end

function M.rename(bufnr)
  bufnr = resolve_bufnr(bufnr)
  if vim.api.nvim_get_current_buf() ~= bufnr then
    return
  end
  local pos = vim.api.nvim_win_get_cursor(0)
  local row1, col0 = pos[1], pos[2]
  local tokens, pairs_idx = lexer.scan(bufnr)
  for i, tok in ipairs(tokens) do
    if lexer.in_tag(tok, row1, col0) then
      local pidx = pairs_idx[i]
      if not pidx then
        vim.notify("tagpair: 光标所在标签没有配对标签", vim.log.levels.INFO)
        return
      end
      local partner = tokens[pidx]
      vim.ui.input({ prompt = "Tag name: ", default = tok.name }, function(input)
        if input == nil or input == "" then
          return
        end
        if not valid_name(input) then
          vim.notify("tagpair: 非法标签名: " .. tostring(input), vim.log.levels.WARN)
          return
        end
        sync.sync_pair(bufnr, tok, partner, input, false)
      end)
      return
    end
  end
  vim.notify("tagpair: 光标不在标签上", vim.log.levels.INFO)
end

function M.attach(bufnr)
  bufnr = resolve_bufnr(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  clear_attached(bufnr)
  local gid = vim.api.nvim_create_augroup("tagpair_buf_" .. bufnr, { clear = true })
  attached_groups[bufnr] = gid

  if M.opts.auto_sync then
    vim.api.nvim_create_autocmd("InsertLeave", {
      group = gid,
      buffer = bufnr,
      desc = "tagpair: auto sync paired XML tag",
      callback = function()
        M.sync_at_cursor(bufnr)
      end,
    })
  end

  if type(M.opts.keymap) == "string" and M.opts.keymap ~= "" then
    vim.keymap.set("n", M.opts.keymap, function()
      M.rename(bufnr)
    end, { buffer = bufnr, noremap = true, silent = true, desc = "tagpair: Rename XML tag pair" })
    attached_keys[bufnr] = M.opts.keymap
  end

  if M.opts.expand_cr then
    vim.keymap.set("i", "<CR>", function()
      if expand.expand_at(bufnr) then
        return
      end
      local keys
      if package.loaded["mini.pairs"] then
        local ok, res = pcall(require("mini.pairs").cr)
        if ok and type(res) == "string" then
          keys = res
        end
      end
      vim.api.nvim_feedkeys(keys or vim.keycode("<CR>"), "in", false)
    end, { buffer = bufnr, silent = true, desc = "tagpair: Expand tag pair on Enter" })
    attached_cr[bufnr] = true
  end

  vim.api.nvim_create_autocmd("BufWipeout", {
    group = gid,
    buffer = bufnr,
    callback = function()
      attached_groups[bufnr] = nil
      attached_keys[bufnr] = nil
      attached_cr[bufnr] = nil
    end,
  })
end

function M.setup(opts)
  M.opts = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
  clear_all_attached()
  local group = vim.api.nvim_create_augroup("tagpair", { clear = true })
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = M.opts.filetypes,
    callback = function(args)
      M.attach(args.buf)
    end,
  })
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) and vim.tbl_contains(M.opts.filetypes, vim.bo[bufnr].filetype) then
      M.attach(bufnr)
    end
  end
end

return M
