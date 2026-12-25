local lexer = require("tagpair.lexer")

local M = {}

local function unit_indent(bufnr)
  if vim.bo[bufnr].expandtab then
    local sw = vim.bo[bufnr].shiftwidth
    if sw == 0 then
      sw = vim.bo[bufnr].tabstop
    end
    return string.rep(" ", sw)
  end
  return "\t"
end

function M.expand_at(bufnr)
  if bufnr == nil or bufnr == 0 then
    bufnr = vim.api.nvim_get_current_buf()
  end
  if vim.api.nvim_get_current_buf() ~= bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  local pos = vim.api.nvim_win_get_cursor(0)
  local row1, col0 = pos[1], pos[2]
  local r0 = row1 - 1
  local line = vim.api.nvim_buf_get_lines(bufnr, r0, r0 + 1, true)[1]
  if not line:sub(1, col0):find(">", 1, true) or not line:sub(col0 + 1):find("<", 1, true) then
    return false
  end

  local tokens, pairs_idx = lexer.scan(bufnr)
  local best_open
  for i, tok in ipairs(tokens) do
    if tok.kind == "open" and tok.tag_erow == r0 and tok.tag_ecol <= col0 then
      local pidx = pairs_idx[i]
      local c = pidx and tokens[pidx]
      if c and c.kind == "close" and c.tag_srow == r0 and col0 <= c.tag_scol then
        local left_gap = line:sub(tok.tag_ecol + 1, col0)
        local right_gap = line:sub(col0 + 1, c.tag_scol)
        if left_gap:match("^%s*$") and right_gap:match("^%s*$") then
          best_open = tok
        end
      end
    end
  end

  if not best_open then
    return false
  end

  local base_ws = line:match("^%s*") or ""
  local inner_ws = base_ws .. unit_indent(bufnr)
  local left = line:sub(1, col0):gsub("%s+$", "")
  local right = line:sub(col0 + 1):gsub("^%s+", "")

  vim.api.nvim_buf_set_lines(bufnr, r0, r0 + 1, false, { left, inner_ws, base_ws .. right })
  vim.api.nvim_win_set_cursor(0, { row1 + 1, #inner_ws })
  return true
end

return M
