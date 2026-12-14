if vim.b.did_vimtypst then
  return
end
vim.b.did_vimtypst = true

require("vimtypst").attach(vim.api.nvim_get_current_buf())
