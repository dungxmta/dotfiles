return {
  "nvim-mini/mini.files",
  opts = {
    windows = {
      preview = true,
      width_focus = 30,
      width_preview = 60,
    },
    options = {
      -- Whether to use for editing directories
      -- Disabled by default in LazyVim because neo-tree is used for that
      use_as_default_explorer = true,
    },
    -- LazyVim's mini-files extra reads these four for its split keys.
    -- Swapped from its defaults: lowercase opens and closes mini.files, uppercase keeps it open.
    mappings = {
      go_in_vertical_plus = "<C-w>v",
      go_in_horizontal_plus = "<C-w>s",
      go_in_vertical = "<C-w>V",
      go_in_horizontal = "<C-w>S",
    },
  },
  init = function()
    -- Ctrl-s applies edits like "=" (LazyVim's Ctrl-s runs :w, which fails in mini.files)
    vim.api.nvim_create_autocmd("User", {
      pattern = "MiniFilesBufferCreate",
      callback = function(ev)
        vim.keymap.set({ "n", "i" }, "<C-s>", function()
          vim.cmd("stopinsert")
          require("mini.files").synchronize()
        end, { buffer = ev.data.buf_id, desc = "Synchronize" })
      end,
    })
  end,
  keys = {
    {
      "<leader>fm",
      function()
        require("mini.files").open(vim.api.nvim_buf_get_name(0), true)
      end,
      desc = "Open mini.files (Directory of Current File)",
    },
    {
      "\\",
      function()
        -- in a CodeDiff tab: focus its Explorer, or hide it when already there (see codediff.lua)
        local action = vim.bo.filetype == "codediff-explorer" and "toggle" or "focus"
        local plug = "<Plug>(codediff-" .. action .. "-explorer)"
        if vim.fn.maparg(plug, "n") ~= "" then
          return vim.api.nvim_feedkeys(vim.keycode(plug), "m", false)
        end
        require("mini.files").open(vim.api.nvim_buf_get_name(0), true)
      end,
      desc = "Open mini.files / CodeDiff Explorer",
    },

    {
      "<leader>fM",
      function()
        require("mini.files").open(vim.uv.cwd(), true)
      end,
      desc = "Open mini.files (cwd)",
    },
  },
}
