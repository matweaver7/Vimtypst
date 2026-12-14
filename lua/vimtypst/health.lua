local M = {}

function M.check()
  local h = vim.health
  local config = require("vimtypst").config

  h.start("vimtypst")

  if vim.fn.has("nvim-0.10") == 1 then
    h.ok("Neovim >= 0.10")
  else
    h.error("Neovim >= 0.10 is required")
  end

  local compiler = config.compiler.cmd
  if vim.fn.executable(compiler) == 1 then
    local version = vim.system({ compiler, "--version" }, { text = true }):wait()
    h.ok(("compiler: %s (%s)"):format(compiler, vim.trim(version.stdout or "")))
  else
    h.error(("compiler '%s' not found in PATH"):format(compiler))
  end

  local viewer = config.viewer.cmd[1]
  if viewer and vim.fn.executable(viewer) == 1 then
    h.ok("viewer: " .. viewer)
  else
    h.warn(("viewer '%s' not found in PATH"):format(tostring(viewer)))
  end

  if config.viewer.tmux then
    if vim.fn.executable("tmux") == 0 then
      h.error("viewer.tmux is set but tmux is not installed")
    elseif not vim.env.TMUX then
      h.warn("viewer.tmux is set but Neovim is not running inside tmux")
    else
      h.ok("running inside tmux")
    end
  end
end

return M
