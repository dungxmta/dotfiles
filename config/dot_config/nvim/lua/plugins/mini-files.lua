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
        -- Enter acts like L: go into a folder, or open a file and close mini.files
        vim.keymap.set("n", "<CR>", function()
          for _ = 1, vim.v.count1 do
            require("mini.files").go_in({ close_on_file = true })
          end
        end, { buffer = ev.data.buf_id, desc = "Go in entry plus" })
      end,
    })
    -- Focused window and the ones left of it set the height (their tallest);
    -- every shorter window grows to it, previews included. Taller previews keep their height
    vim.api.nvim_create_autocmd("User", {
      pattern = "MiniFilesWindowUpdate",
      callback = function(ev)
        local state = require("mini.files").get_explorer_state()
        if not state then return end
        local focus_path = state.branch[state.depth_focus]
        local fidx, idx
        for i, w in ipairs(state.windows) do
          if w.path == focus_path then fidx = i end
          if w.win_id == ev.data.win_id then idx = i end
        end
        if not (fidx and idx) then return end
        local tallest = 0
        for i = 1, fidx do
          tallest = math.max(tallest, vim.api.nvim_win_get_height(state.windows[i].win_id))
        end
        local cfg = vim.api.nvim_win_get_config(ev.data.win_id)
        if cfg.height < tallest then
          cfg.height = tallest
          vim.api.nvim_win_set_config(ev.data.win_id, cfg)
        end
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
