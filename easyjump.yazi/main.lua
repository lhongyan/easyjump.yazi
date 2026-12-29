--- @since 26.5.6

--- Generate single labels from first_keys and second_keys combined
---@param first_keys string[]
---@param second_keys string[]
---@return string[]
local function generate_single_labels(first_keys, second_keys)
  local labels = {}
  -- Add all first_keys
  for _, k in ipairs(first_keys) do
    table.insert(labels, k)
  end
  -- Add all second_keys
  for _, k in ipairs(second_keys) do
    table.insert(labels, k)
  end
  return labels
end

--- Generate double labels from first_keys × second_keys
---@param first_keys string[]
---@param second_keys string[]
---@return string[]
local function generate_double_labels(first_keys, second_keys)
  local labels = {}
  for _, fk in ipairs(first_keys) do
    for _, sk in ipairs(second_keys) do
      table.insert(labels, fk .. sk)
    end
  end
  return labels
end

--- Generate input key candidates
---@param first_keys string[]
---@param second_keys string[]
---@return string[]
local function generate_input_keys(first_keys, second_keys)
  local keys = {}
  local seen = {}
  -- Add all first_keys
  for _, k in ipairs(first_keys) do
    if not seen[k] then
      table.insert(keys, k)
      seen[k] = true
    end
  end

  -- Add all second_keys
  for _, k in ipairs(second_keys) do
    if not seen[k] then
      table.insert(keys, k)
      seen[k] = true
    end
  end

  -- Add control keys
  table.insert(keys, "<Esc>")
  table.insert(keys, "<Backspace>")
  return keys
end

--- Build lookup table from label list
---@param labels string[]
---@return table<string, number>
local function build_label_lookup(labels)
  local lookup = {}
  for i, v in ipairs(labels) do
    lookup[v] = i
  end
  return lookup
end

--- Build input candidates for ya.which
---@param input_keys string[]
---@return table[]
local function build_input_cands(input_keys)
  local cands = {}
  for _, v in ipairs(input_keys) do
    table.insert(cands, { on = v })
  end
  return cands
end

--- Validate that first_keys and second_keys don't overlap
---@param first_keys string[]
---@param second_keys string[]
---@return boolean, string?
local function validate_keys(first_keys, second_keys)
  local first_set = {}
  for _, k in ipairs(first_keys) do
    first_set[k] = true
  end
  for _, k in ipairs(second_keys) do
    if first_set[k] then
      return false,
        "Key '"
          .. k
          .. "' appears in both first_keys and second_keys. They must not overlap."
    end
  end
  return true, nil
end

local status_ej = function(self)
  local style = self:style()
  return ui.Line({
    ui.Span("[EJ] "):style(style.main),
  })
end

local function build_label_line(st, pos)
  if st.current_files_count > #st.single_labels then
    local lbl = st.double_labels[pos]
    if lbl and st.double_first_key ~= nil and lbl:sub(1, 1) == st.double_first_key then
      return ui.Line({
        ui.Span(lbl:sub(1, 1)):fg(st.opt_first_key_fg):bg(st.opt_label_bg),
        ui.Span(lbl:sub(2, 2) .. " "):fg(st.opt_icon_fg):bg(st.opt_label_bg),
      })
    elseif lbl then
      return ui.Line({
        ui.Span(lbl .. " "):fg(st.opt_icon_fg):bg(st.opt_label_bg),
      })
    end
  else
    local lbl = st.single_labels[pos]
    if lbl then
      return ui.Line({
        ui.Span(lbl .. " "):fg(st.opt_icon_fg):bg(st.opt_label_bg),
      })
    end
  end
  return ui.Line({})
end

local function build_overlay_line(st, pos, w)
  local lbl = st.current_files_count > #st.single_labels and st.double_labels[pos] or st.single_labels[pos]
  if not lbl then
    return ui.Line({})
  end
  local filler = ui.Span(string.rep(" ", math.max(0, w - #lbl))):bg(st.opt_label_bg)
  if #lbl == 2 and st.double_first_key ~= nil and lbl:sub(1, 1) == st.double_first_key then
    return ui.Line({
      ui.Span(lbl:sub(1, 1)):fg(st.opt_first_key_fg):bg(st.opt_label_bg),
      ui.Span(lbl:sub(2, 2)):fg(st.opt_icon_fg):bg(st.opt_label_bg),
      filler,
    })
  end
  return ui.Line({
    ui.Span(lbl):fg(st.opt_icon_fg):bg(st.opt_label_bg),
    filler,
  })
end

local overlay_st = nil

local PreviewOverlay = { _id = "easyjump_preview_overlay" }
PreviewOverlay.__index = PreviewOverlay

function PreviewOverlay:new(area)
  return setmetatable({ _area = area }, self)
end

function PreviewOverlay:reflow()
  return {}
end

function PreviewOverlay:redraw()
  local st = overlay_st
  if not st or not st.preview_marks or #st.preview_marks == 0 then
    return {}
  end

  local area = ui.area("preview")

  local by_row = {}
  local max_row = 0
  for _, m in ipairs(st.preview_marks) do
    by_row[m.row] = m
    if m.row > max_row then
      max_row = m.row
    end
  end
  local lines = { ui.Line({ ui.Span("") }) }
  for r = 1, max_row do
    local m = by_row[r]
    if m then
      local dx = m.dx or 0
      local line = build_overlay_line(st, m.label_idx, st.opt_preview_w - dx)
      if dx > 0 then
        line = ui.Line({ ui.Span(string.rep(" ", dx)):bg(st.opt_label_bg), line })
      end
      lines[r + 1] = line
    else
      lines[r + 1] = ui.Line({ ui.Span("") })
    end
  end
  return { ui.Text(lines):area(area) }
end

---@param st easyjump.state
local toggle_ui = ya.sync(function(st)
  if st.entity_label_id or st.status_ej_id then
    Entity:children_remove(st.entity_label_id)
    Status:children_remove(st.status_ej_id)
    if st.modal_overlay_id then
      Modal:children_remove(st.modal_overlay_id)
      st.modal_overlay_id = nil
    end
    overlay_st = nil
    st.entity_label_id = nil
    st.status_ej_id = nil
    st.preview_marks = nil
    Entity._inc = Entity._inc - 1
    Status._inc = Status._inc - 1
    ui.render()
    return
  end

  local entity_label = function(self)
    local pos = st.files_indices[tostring(self._file.url)]
    if not pos then
      return ui.Line({})
    end
    return build_label_line(st, pos)
  end
  st.entity_label_id = Entity:children_add(entity_label, 2001)
  st.status_ej_id = Status:children_add(status_ej, 1001, Status.LEFT)

  if st.preview_marks and #st.preview_marks > 0 and Modal then
    overlay_st = st
    st.modal_overlay_id = Modal:children_add(PreviewOverlay, 100)
  end

  ui.render()
end)

---@param state easyjump.state
---@param str string?
local update_double_first_key = ya.sync(function(state, str)
  state.double_first_key = str
  ui.render()
end)

---@class(exact) easyjump.state
---@field opt_icon_fg string
---@field opt_first_key_fg string
---@field single_labels string[]
---@field double_labels string[]
---@field input_keys string[]
---@field single_key_files table<string, number>
---@field double_key_files table<string, number>
---@field input_cands table[]
---@field entity_label_id number
---@field status_ej_id number
---@field files_indices table<string, number> # file url to label index (Entity panes)
---@field opt_panes string[]
---@field opt_label_bg string
---@field opt_preview_dx number
---@field opt_preview_w number
---@field modal_overlay_id number?
---@field preview_marks table[]? # { row, label_idx, dx }
---@field orig_tab_redraw function?
---@field current_files_count number
---@field double_first_key string?

---@class easyjump.InitResult
---@field current_files_count number
---@field targets table[] # { url, pane, pos, offset, cursor } in label order
---@field first_key_of_label table<string, string>
---@field single_labels string[]
---@field input_keys string[]
---@field single_key_files table<string, number>
---@field double_key_files table<string, number>
---@field input_cands table[]

-- Collect visible files across parent / current / preview panes
---@param state easyjump.state
---@return easyjump.InitResult?
local init = ya.sync(function(state)
  state.files_indices = {}
  state.preview_marks = {}
  local targets = {}

  for _, pane in ipairs(state.opt_panes) do
    local folder
    if pane == "parent" then
      folder = cx.active.parent
    elseif pane == "current" then
      folder = cx.active.current
    elseif pane == "preview" then
      folder = cx.active.preview and cx.active.preview.folder
    end

    if folder and folder.window then
      for i, file in ipairs(folder.window) do
        local url = tostring(file.url)
        local exists = state.files_indices[url]
        if not exists then
          for _, m in ipairs(state.preview_marks) do
            if targets[m.label_idx] and targets[m.label_idx].url == url then
              exists = m.label_idx
              break
            end
          end
        end
        if not exists then
          exists = #targets + 1
          targets[exists] = {
            url = url,
            pane = pane,
            pos = i,
            offset = folder.offset or 0,
            cursor = folder.cursor or 0,
          }
          if pane == "preview" then
            state.preview_marks[#state.preview_marks + 1] = { row = i, label_idx = exists, dx = state.opt_preview_dx }
          else
            state.files_indices[url] = exists
          end
        end
      end
    end
  end

  state.current_files_count = #targets
  local first_key_of_label = {}
  if state.current_files_count > #state.single_labels then
    for i = 1, math.min(state.current_files_count, #state.double_labels) do
      first_key_of_label[state.double_labels[i]:sub(1, 1)] = true
    end
  end

  return {
    current_files_count = state.current_files_count,
    targets = targets,
    first_key_of_label = first_key_of_label,
    single_labels = state.single_labels,
    input_keys = state.input_keys,
    single_key_files = state.single_key_files,
    double_key_files = state.double_key_files,
    input_cands = state.input_cands,
  }
end)

---@param state easyjump.state
local clear_state = ya.sync(function(state)
  state.files_indices = nil
  state.current_files_count = nil
  state.double_first_key = nil
end)

return {
  ---@param state easyjump.state
  setup = function(state, opts)
    local keys = require(".keys")
    opts = opts or {}
    state.opt_icon_fg = opts.icon_fg or "#fda1a1"
    state.opt_first_key_fg = opts.first_key_fg or "#df6249"
    state.opt_label_bg = opts.label_bg or "#282828"
    state.opt_preview_dx = opts.preview_dx or 0
    state.opt_preview_w = opts.preview_w or 4

    local default_panes = { "parent", "current", "preview" }
    local allowed = { parent = true, current = true, preview = true }
    local panes, seen = {}, {}
    for _, p in ipairs(opts.panes or default_panes) do
      if allowed[p] and not seen[p] then
        panes[#panes + 1] = p
        seen[p] = true
      end
    end
    state.opt_panes = #panes > 0 and panes or default_panes

    -- Configure hint keys
    local using_custom_keys = opts.first_keys ~= nil or opts.second_keys ~= nil
    local first_keys =
      keys.normalize_keys(opts.first_keys or keys.DEFAULT_FIRST_KEYS)
    local second_keys =
      keys.normalize_keys(opts.second_keys or keys.DEFAULT_SECOND_KEYS)

    -- Validate that first_keys and second_keys don't overlap
    local valid, err = validate_keys(first_keys, second_keys)
    if not valid then
      ya.notify({
        title = "easyjump",
        content = err .. " Falling back to defaults.",
        timeout = 5,
        level = "error",
      })
      -- Fall back to defaults
      first_keys = keys.DEFAULT_FIRST_KEYS
      second_keys = keys.DEFAULT_SECOND_KEYS
      using_custom_keys = false
    end

    -- Generate labels
    -- Use default labels for backward compatibility unless custom keys are provided
    if using_custom_keys then
      state.single_labels = generate_single_labels(first_keys, second_keys)
      state.double_labels = generate_double_labels(first_keys, second_keys)
    else
      state.single_labels = keys.DEFAULT_SINGLE_LABELS
      state.double_labels = keys.DEFAULT_DOUBLE_LABELS
    end
    state.input_keys = generate_input_keys(first_keys, second_keys)

    -- Build lookup tables
    state.single_key_files = build_label_lookup(state.single_labels)
    state.double_key_files = build_label_lookup(state.double_labels)
    state.input_cands = build_input_cands(state.input_keys)
  end,

  entry = function(_, _)
    local ctx = init()

    if ctx == nil or ctx.current_files_count == 0 then
      return
    end

    toggle_ui()
    require(".input").read_input(ctx, update_double_first_key)
    toggle_ui()
    clear_state()
  end,
}
