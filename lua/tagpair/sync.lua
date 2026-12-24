local M = {}

local function undojoin()
  pcall(vim.cmd, "silent! undojoin")
end

function M.sync_pair(bufnr, token, partner, new_name, join_insert)
  if not token or not partner then
    return false
  end
  local edits = {}
  for _, t in ipairs({ token, partner }) do
    if t.name ~= new_name then
      edits[#edits + 1] = {
        srow = t.name_srow,
        scol = t.name_scol,
        ecol = t.name_ecol,
      }
    end
  end
  if #edits == 0 then
    return false
  end
  table.sort(edits, function(a, b)
    if a.srow ~= b.srow then
      return a.srow > b.srow
    end
    return a.scol > b.scol
  end)

  if join_insert then
    undojoin()
  end
  for i, e in ipairs(edits) do
    if i > 1 then
      undojoin()
    end
    vim.api.nvim_buf_set_text(bufnr, e.srow, e.scol, e.srow, e.ecol, { new_name })
  end
  return true
end

return M
