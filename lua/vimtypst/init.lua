-- vimtypst: vimtex-style compile-on-save and external PDF viewing for Typst.
local M = {}

---@class vimtypst.Config
local defaults = {
  compiler = {
    -- Executable to run. Must accept the typst CLI's `compile` arguments.
    cmd = "typst",
    -- Extra arguments, inserted after `compile` and before the input file,
    -- e.g. { "--root", "..", "--font-path", "fonts" }.
    args = {},
  },
  -- Compile the main file every time a typst buffer is written.
  compile_on_save = true,
  viewer = {
    -- Command used to open the PDF. "{pdf}" is replaced with the PDF path.
    cmd = { "pappy", "{pdf}" },
    -- Open the viewer in a tmux pane next to Neovim instead of as a
    -- standalone process.
    tmux = true,
    -- Arguments passed to `tmux split-window`. -d keeps focus in Neovim,
    -- -h splits side by side.
    tmux_split = { "-d", "-h" },
    -- Close the viewer when you quit Neovim or close the last buffer of the
    -- document.
    close_on_quit = true,
  },
  -- Set up <localleader>ll (compile) and <localleader>lv (view).
  mappings = true,
}

local configured = false
M.config = vim.deepcopy(defaults)

-- Per main file: the running compile job and the open viewer.
local jobs = {}
local viewers = {}

-- Like vim.tbl_deep_extend("force"), but lists are replaced, not merged by index.
local function merge(base, override)
  local out = vim.deepcopy(base)
  for k, v in pairs(override or {}) do
    if type(v) == "table" and type(out[k]) == "table" and not vim.islist(v) and not vim.islist(out[k]) then
      out[k] = merge(out[k], v)
    else
      out[k] = vim.deepcopy(v)
    end
  end
  return out
end

---@param opts? vimtypst.Config
function M.setup(opts)
  M.config = merge(defaults, opts or {})
  configured = true
end

local function notify(msg, level)
  vim.notify("vimtypst: " .. msg, level or vim.log.levels.INFO)
end

--- The file to compile for a buffer: `vim.b.vimtypst_main`, then
--- `vim.g.vimtypst_main`, then the buffer itself.
function M.main_file(buf)
  buf = (buf == nil or buf == 0) and vim.api.nvim_get_current_buf() or buf
  local main = vim.b[buf].vimtypst_main or vim.g.vimtypst_main or vim.api.nvim_buf_get_name(buf)
  return vim.fn.fnamemodify(vim.fn.expand(main), ":p")
end

function M.pdf_file(main)
  return vim.fn.fnamemodify(main, ":r") .. ".pdf"
end

-- Typst reports paths relative to the project root (by default the main
-- file's directory). Find the one that exists.
local function resolve(name, dir)
  for _, candidate in ipairs({ name, dir .. "/" .. name:gsub("^/", "") }) do
    if vim.uv.fs_stat(candidate) then
      return vim.fn.fnamemodify(candidate, ":p")
    end
  end
  return name
end

local function set_quickfix(output, main)
  local dir = vim.fn.fnamemodify(main, ":h")
  local items = {}
  for line in output:gmatch("[^\n]+") do
    local file, lnum, col, kind, msg = line:match("^(.-):(%d+):(%d+): (%a+): (.*)$")
    if file then
      table.insert(items, {
        filename = resolve(file, dir),
        lnum = tonumber(lnum),
        col = tonumber(col),
        type = kind:sub(1, 1):upper(),
        text = msg,
      })
    elseif #items == 0 then
      -- Errors without a location, e.g. "error: file not found".
      table.insert(items, { text = line })
    end
  end
  vim.fn.setqflist({}, " ", { title = "typst: " .. vim.fn.fnamemodify(main, ":t"), items = items })
  return items
end

--- Compile the main file for `buf`. `on_success(main)` runs after a clean compile.
function M.compile(buf, on_success)
  local c = M.config.compiler
  if vim.fn.executable(c.cmd) == 0 then
    notify(("compiler '%s' not found in PATH"):format(c.cmd), vim.log.levels.ERROR)
    return
  end
  local main = M.main_file(buf)
  local cmd = { c.cmd, "compile", "--diagnostic-format", "short" }
  vim.list_extend(cmd, c.args)
  vim.list_extend(cmd, { main, M.pdf_file(main) })

  -- A newer save supersedes an in-flight compile.
  if jobs[main] then
    jobs[main]:kill("sigterm")
  end

  local job
  job = vim.system(
    cmd,
    { cwd = vim.fn.fnamemodify(main, ":h"), text = true },
    vim.schedule_wrap(function(res)
      if jobs[main] ~= job then
        return
      end
      jobs[main] = nil
      local out = (res.stderr or "") .. (res.stdout or "")
      if res.code == 0 then
        set_quickfix(out, main) -- keeps warnings, clears old errors
        if on_success then
          on_success(main)
        end
      else
        local items = set_quickfix(out, main)
        notify(("compile failed (%d issue%s, see :copen)"):format(#items, #items == 1 and "" or "s"),
          vim.log.levels.ERROR)
      end
    end)
  )
  jobs[main] = job
end

local function expand_cmd(cmd, pdf)
  return vim.tbl_map(function(arg)
    return (arg:gsub("{pdf}", function()
      return pdf
    end))
  end, cmd)
end

local function tmux_pane_alive(id)
  return vim.system({ "tmux", "display-message", "-p", "-t", id, "#{pane_id}" }):wait().code == 0
end

local function open_viewer(main)
  local v = M.config.viewer
  local cmd = expand_cmd(v.cmd, M.pdf_file(main))
  local current = viewers[main]

  if v.tmux then
    if not vim.env.TMUX then
      notify("viewer.tmux is set but Neovim is not running inside tmux", vim.log.levels.WARN)
      return
    end
    if current and current.pane and tmux_pane_alive(current.pane) then
      return -- already open; the viewer reloads on its own
    end
    local tmux = { "tmux", "split-window" }
    vim.list_extend(tmux, v.tmux_split)
    vim.list_extend(tmux, { "-P", "-F", "#{pane_id}" })
    vim.list_extend(tmux, cmd)
    local res = vim.system(tmux, { text = true }):wait()
    if res.code ~= 0 then
      notify("tmux split-window failed: " .. vim.trim(res.stderr or ""), vim.log.levels.ERROR)
      return
    end
    viewers[main] = { pane = vim.trim(res.stdout) }
  else
    if current and current.running then
      return
    end
    local entry = { running = true }
    local ok, proc = pcall(vim.system, cmd, { detach = true }, function()
      entry.running = false
    end)
    if not ok then
      notify("could not start viewer: " .. tostring(proc), vim.log.levels.ERROR)
      return
    end
    entry.proc = proc
    viewers[main] = entry
  end
end

--- Close the viewer opened for `main`, if it's still open.
function M.close_viewer(main)
  local entry = viewers[main]
  viewers[main] = nil
  if not entry then
    return
  end
  if entry.pane then
    vim.system({ "tmux", "kill-pane", "-t", entry.pane }):wait()
  elseif entry.proc and entry.running then
    entry.proc:kill("sigterm")
  end
end

--- Close every viewer this Neovim instance opened.
function M.close_all_viewers()
  for main in pairs(vim.deepcopy(viewers)) do
    M.close_viewer(main)
  end
end

-- Is any other loaded typst buffer using the same main file?
local function main_still_open(main, except)
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if b ~= except and vim.api.nvim_buf_is_loaded(b) and vim.b[b].did_vimtypst and M.main_file(b) == main then
      return true
    end
  end
  return false
end

--- Open the PDF for `buf` in the viewer, compiling first if there is no PDF yet.
function M.view(buf)
  local main = M.main_file(buf)
  if vim.uv.fs_stat(M.pdf_file(main)) then
    open_viewer(main)
  else
    M.compile(buf, open_viewer)
  end
end

--- Set up autocommands, commands and mappings for a typst buffer.
function M.attach(buf)
  if not configured and type(vim.g.vimtypst) == "table" then
    M.setup(vim.g.vimtypst)
  end

  local group = vim.api.nvim_create_augroup("vimtypst_" .. buf, { clear = true })

  if M.config.compile_on_save then
    vim.api.nvim_create_autocmd("BufWritePost", {
      buffer = buf,
      group = group,
      callback = function(ev)
        M.compile(ev.buf)
      end,
    })
  end

  if M.config.viewer.close_on_quit then
    vim.api.nvim_create_autocmd("BufUnload", {
      buffer = buf,
      group = group,
      callback = function(ev)
        local main = M.main_file(ev.buf)
        if not main_still_open(main, ev.buf) then
          M.close_viewer(main)
        end
      end,
    })
    vim.api.nvim_create_autocmd("VimLeavePre", {
      group = vim.api.nvim_create_augroup("vimtypst_quit", { clear = true }),
      callback = M.close_all_viewers,
    })
  end

  vim.api.nvim_buf_create_user_command(buf, "TypstCompile", function()
    M.compile(buf)
  end, { desc = "Compile the Typst document" })
  vim.api.nvim_buf_create_user_command(buf, "TypstView", function()
    M.view(buf)
  end, { desc = "Open the compiled PDF in the viewer" })

  if M.config.mappings then
    vim.keymap.set("n", "<localleader>ll", function()
      M.compile(buf)
    end, { buffer = buf, desc = "Typst compile" })
    vim.keymap.set("n", "<localleader>lv", function()
      M.view(buf)
    end, { buffer = buf, desc = "Typst view" })
  end
end

return M
