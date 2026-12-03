-- Explorer visibility matched with mini.files (see mini-files.lua):
-- g. dotfiles (shown), gi git-ignored (shown), gI the always_hidden list (hidden).
-- `exclude` wins over hidden/ignored: only gI brings the list back. H / I still work.
local always_hidden = { ".git", ".DS_Store", "node_modules" }

return {
  "folke/snacks.nvim",
  opts = {
    picker = {
      sources = {
        explorer = {
          hidden = true,
          ignored = true,
          exclude = always_hidden,
          actions = {
            toggle_always_hidden = function(picker)
              picker.opts.exclude = #picker.opts.exclude > 0 and {} or always_hidden
              require("snacks.explorer.actions").update(picker, { refresh = true })
            end,
          },
          win = {
            list = {
              keys = {
                ["g."] = "toggle_hidden",
                ["gi"] = "toggle_ignored",
                ["gI"] = "toggle_always_hidden",
              },
            },
          },
        },
      },
    },
  },
}
