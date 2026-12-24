local M = {}

local function build_offsets(lines)
  local offsets = { 0 }
  for i = 1, #lines do
    offsets[i + 1] = offsets[i] + #lines[i] + 1
  end
  return offsets
end

local function pos_to_rowcol(offsets, off0)
  local lo, hi = 1, #offsets
  while lo < hi do
    local mid = math.floor((lo + hi + 1) / 2)
    if offsets[mid] <= off0 then
      lo = mid
    else
      hi = mid - 1
    end
  end
  return lo - 1, off0 - offsets[lo]
end

local function mask_blocks(text)
  local spans = {}
  local from = 1
  while true do
    local s = text:find("<[%!?]", from)
    if not s then
      break
    end
    local head4 = text:sub(s, s + 3)
    local close_lit, body_start
    if head4 == "<!--" then
      close_lit, body_start = "-->", s + 4
    elseif text:sub(s, s + 8) == "<![CDATA[" then
      close_lit, body_start = "]]>", s + 9
    elseif text:sub(s, s + 1) == "<?" then
      close_lit, body_start = "?>", s + 2
    else
      from = s + 2
    end
    if close_lit then
      local _, close_e = text:find(close_lit, body_start, true)
      local e = close_e or #text
      spans[#spans + 1] = { s, e }
      from = e + 1
    end
  end

  if #spans == 0 then
    return text
  end
  local out, pos = {}, 1
  for _, sp in ipairs(spans) do
    out[#out + 1] = text:sub(pos, sp[1] - 1)
    out[#out + 1] = text:sub(sp[1], sp[2]):gsub("[^\n]", " ")
    pos = sp[2] + 1
  end
  out[#out + 1] = text:sub(pos)
  return table.concat(out)
end

local function find_tag_end(text, from_idx)
  local q = nil
  for i = from_idx, #text do
    local b = text:byte(i)
    if q then
      if b == q then
        q = nil
      end
    elseif b == 34 or b == 39 then
      q = b
    elseif b == 62 then
      return i
    end
  end
  return nil
end

local function pair_tokens(tokens)
  local pairs_idx = {}
  local stack = {}
  for i, tok in ipairs(tokens) do
    if tok.kind == "open" then
      stack[#stack + 1] = i
    elseif tok.kind == "close" then
      if #stack > 0 then
        local j = table.remove(stack)
        pairs_idx[i] = j
        pairs_idx[j] = i
      end
    end
  end
  return pairs_idx
end

function M.scan(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local offsets = build_offsets(lines)
  local text = table.concat(lines, "\n")
  text = mask_blocks(text)

  local tokens = {}
  local init = 1
  local n = #text
  while init <= n do
    local lt = text:find("<", init, true)
    if not lt then
      break
    end
    if text:sub(lt, lt + 1) == "<!" then
      local gt = find_tag_end(text, lt + 2)
      init = gt and (gt + 1) or (lt + 2)
    else
      local is_close = text:sub(lt + 1, lt + 1) == "/"
      local name_start = lt + (is_close and 2 or 1)
      local name_s_idx, name_e_idx, name = text:find("^([%a_][%w%.%-_:]*)", name_start)
      if name then
        local next_ch = text:sub(name_e_idx + 1, name_e_idx + 1)
        if next_ch:match("^[%s/>]$") then
          local gt = find_tag_end(text, name_e_idx + 1)
          if gt then
            local kind
            if is_close then
              kind = "close"
            elseif text:sub(gt - 1, gt - 1) == "/" then
              kind = "selfclose"
            else
              kind = "open"
            end
            local name_srow, name_scol = pos_to_rowcol(offsets, name_s_idx - 1)
            local _, name_ecol = pos_to_rowcol(offsets, name_e_idx)
            local tag_srow, tag_scol = pos_to_rowcol(offsets, lt - 1)
            local tag_erow, tag_ecol = pos_to_rowcol(offsets, gt)
            tokens[#tokens + 1] = {
              kind = kind,
              name = name,
              name_srow = name_srow,
              name_scol = name_scol,
              name_ecol = name_ecol,
              tag_srow = tag_srow,
              tag_scol = tag_scol,
              tag_erow = tag_erow,
              tag_ecol = tag_ecol,
            }
            init = gt + 1
          else
            init = lt + 1
          end
        else
          init = lt + 1
        end
      else
        init = lt + 1
      end
    end
  end

  return tokens, pair_tokens(tokens)
end

function M.in_name(tok, row1, col0)
  return row1 - 1 == tok.name_srow and col0 >= tok.name_scol and col0 < tok.name_ecol
end

function M.in_tag(tok, row1, col0)
  local r0 = row1 - 1
  local after_start = r0 > tok.tag_srow or (r0 == tok.tag_srow and col0 >= tok.tag_scol)
  local before_end = r0 < tok.tag_erow or (r0 == tok.tag_erow and col0 < tok.tag_ecol)
  return after_start and before_end
end

return M
