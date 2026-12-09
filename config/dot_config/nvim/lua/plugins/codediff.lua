-- Also used as git mergetool: ~/.config/zsh/script/git-mergetool-codediff.sh
-- Defaults already give side-by-side diffs and explorer auto-refresh.
-- Keymaps below are CodeDiff's full table (buffer-local in CodeDiff tabs, g? for help); "*" marks a change.

-- Pick a branch, remote branch or tag (most recent first); <CR> with no match uses the typed text (sha, HEAD~3)
local function pick_rev(title, on_pick)
  Snacks.picker.pick({
    title = title,
    finder = "proc",
    cmd = "git",
    args = {
      "for-each-ref",
      "--sort=-committerdate",
      "--format=%(refname:short)",
      "refs/heads",
      "refs/remotes",
      "refs/tags",
    },
    cwd = Snacks.git.get_root(),
    transform = function(item)
      item.rev = item.text
    end,
    format = "text",
    preview = function(ctx)
      Snacks.picker.preview.cmd({ "git", "log", "--oneline", "--decorate", "--color", "-50", ctx.item.rev }, ctx)
    end,
    confirm = function(picker, item)
      local rev = item and item.rev or vim.trim(picker.input.filter.pattern)
      picker:close()
      if rev ~= "" then
        on_pick(rev)
      end
    end,
  })
end

-- Two picks, A (left) then B (right): sep nil runs "CodeDiff A B", "..." runs "CodeDiff A...B"
local function pick_two(sep)
  pick_rev("Base (left)", function(a)
    pick_rev("Compare " .. a .. " with (right)", function(b)
      vim.cmd.CodeDiff({ args = sep and { a .. sep .. b } or { a, b } })
    end)
  end)
end

-- Merge view: move the result pane between bottom and center (three columns), like the plugin builds them.
-- Flips the global option, so the choice also sticks for later merges. Uses CodeDiff internals (v4.0.6).
local function toggle_merge_layout(tabpage)
  local s = require("codediff.ui.lifecycle").get_session(tabpage)
  local diff = require("codediff.config").options.diff
  local center = diff.conflict_result_position ~= "center"
  diff.conflict_result_position = center and "center" or "bottom"
  if center then
    vim.fn.win_splitmove(s.result_win, s.original_win, { vertical = true, rightbelow = true })
  else
    vim.fn.win_splitmove(s.result_win, s.modified_win, { rightbelow = true })
    vim.fn.win_splitmove(s.original_win, s.modified_win, { vertical = true, rightbelow = false })
  end
  require("codediff.ui.layout").arrange(tabpage)
  vim.cmd.syncbind()
end

return {
  {
    "folke/which-key.nvim",
    optional = true,
    opts = {
      spec = {
        { "<leader>gd", group = "git diff" },
      },
    },
  },
  {
    "esmuellert/codediff.nvim",
    cmd = "CodeDiff",
    keys = {
      { "<leader>gdd", "<cmd>CodeDiff<cr>", desc = "Diff Working Tree" },
      { "<leader>gds", "<cmd>CodeDiff --staged<cr>", desc = "Diff Staged" },
      { "<leader>gdf", "<cmd>CodeDiff file HEAD<cr>", desc = "Diff File vs HEAD" },
      {
        "<leader>gdm",
        function()
          vim.cmd.CodeDiff({ args = { "merge", vim.fn.expand("%:p") } })
        end,
        desc = "Merge Conflicts (File)",
      },
      {
        "<leader>gdb",
        function()
          pick_rev("Diff working tree vs", function(rev)
            vim.cmd.CodeDiff({ args = { rev } })
          end)
        end,
        desc = "Diff vs Rev",
      },
      {
        "<leader>gdB",
        function()
          pick_rev("Diff working tree vs merge-base of", function(rev)
            vim.cmd.CodeDiff({ args = { rev .. "..." } })
          end)
        end,
        desc = "Diff vs Rev (merge-base)",
      },
      {
        "<leader>gdc",
        function()
          pick_two()
        end,
        desc = "Diff Two Revs",
      },
      {
        "<leader>gdC",
        function()
          pick_two("...")
        end,
        desc = "Diff Two Revs (merge-base)",
      },
      { "<leader>gH", "<cmd>CodeDiff history<cr>", desc = "Git History" },
    },
    init = function()
      -- Explorer only (lazygit-style), via CodeDiff's own keys: <space> = "-" stage/unstage file, e = "gf" open file
      vim.api.nvim_create_autocmd("FileType", {
        pattern = "codediff-explorer",
        callback = function(ev)
          local opts = { buffer = ev.buf, remap = true, nowait = true }
          vim.keymap.set("n", "<space>", "-", vim.tbl_extend("force", opts, { desc = "Stage/unstage file" }))
          vim.keymap.set("n", "e", "gf", vim.tbl_extend("force", opts, { desc = "Open file in editor" }))
        end,
      })
      -- Name the which-key "t" group (tl/tc) in every buffer CodeDiff shows; its User events fire before buffers swap in
      vim.api.nvim_create_autocmd("BufWinEnter", {
        callback = function(ev)
          local lifecycle = package.loaded["codediff.ui.lifecycle"]
          local ok, wk = pcall(require, "which-key")
          if ok and lifecycle and lifecycle.get_session(vim.api.nvim_get_current_tabpage()) then
            wk.add({ "t", group = "toggle", buffer = ev.buf })
          end
        end,
      })
      -- Read-only diff panes (git revisions and the index; not the merge view's :2/:3): c/C = ]c/[c next/prev hunk
      vim.api.nvim_create_autocmd("BufWinEnter", {
        pattern = "codediff://*",
        callback = function(ev)
          if ev.file:match("///:[23]/") then
            return
          end
          local opts = { buffer = ev.buf, remap = true, nowait = true }
          vim.keymap.set("n", "c", "]c", vim.tbl_extend("force", opts, { desc = "Next hunk" }))
          vim.keymap.set("n", "C", "[c", vim.tbl_extend("force", opts, { desc = "Prev hunk" }))
        end,
      })
    end,
    config = function(_, opts)
      require("codediff").setup(opts)
      -- tl in a merge view toggles the result pane position instead of refusing (plugin warns "conflict mode")
      local view = require("codediff.ui.view")
      local toggle_layout = view.toggle_layout
      view.toggle_layout = function(tabpage)
        tabpage = tabpage or vim.api.nvim_get_current_tabpage()
        local s = require("codediff.ui.lifecycle").get_session(tabpage)
        if not (s and s.result_win and vim.api.nvim_win_is_valid(s.result_win)) then
          return toggle_layout(tabpage)
        end
        local ok, err = pcall(toggle_merge_layout, tabpage)
        if not ok then
          vim.notify("CodeDiff merge layout toggle failed: " .. err, vim.log.levels.WARN)
        end
        return ok
      end
      -- Merge conflict gutter: heavy box glyphs instead of the plugin's hardcoded ╭─ │ ╰─ and "[" (one line);
      -- once decided, the middle line (upper one when even; both lines of a 2-line block) shows ✔ accepted/resolved or ✖ rejected
      local glyphs = { ["╭─"] = "┏", ["│ "] = "┃ ", ["╰─"] = "┗", ["["] = "✖" }
      local icons = { CodeDiffConflictSignAccepted = "✔", CodeDiffConflictSignResolved = "✔", CodeDiffConflictSignRejected = "✖" }
      local function restyle(projections)
        for _, p in ipairs(projections or {}) do
          if not p.restyled then
            p.restyled = true
            local all = {}
            for line, line_markers in pairs(p.markers or {}) do
              for offset, text in pairs(line_markers) do
                all[#all + 1] = { line, offset }
                line_markers[offset] = glyphs[text] or text
              end
            end
            local icon = icons[p.highlight]
            if icon then
              table.sort(all, function(a, b)
                return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2])
              end)
              for i = math.floor((#all + 1) / 2), #all == 2 and 2 or math.floor((#all + 1) / 2) do
                p.markers[all[i][1]][all[i][2]] = icon
              end
            end
          end
        end
      end
      local signcolumn = require("codediff.ui.conflict.gutter.signcolumn")
      local statuscolumn = require("codediff.ui.conflict.gutter.statuscolumn")
      local render, update = signcolumn.render, statuscolumn.update
      signcolumn.render = function(bufnr, projections, ns)
        restyle(projections)
        return render(bufnr, projections, ns)
      end
      statuscolumn.update = function(win, projections, counts)
        restyle(projections)
        return update(win, projections, counts)
      end
      -- Merge view, incoming/current panes only (read-only): x/X = ]x/[x, c* = <leader>c* (ct, co, cb, cx, cT...)
      local conflict = require("codediff.ui.conflict")
      local setup_conflict_keymaps = conflict.setup_keymaps
      conflict.setup_keymaps = function(tabpage)
        setup_conflict_keymaps(tabpage)
        local lifecycle = require("codediff.ui.lifecycle")
        local s = lifecycle.get_session(tabpage)
        if not s then
          return
        end
        local keys = opts.keymaps.conflict
        local maps = { x = keys.next_conflict, X = keys.prev_conflict }
        for _, lhs in pairs(keys) do
          local suffix = lhs:match("^<leader>c(.+)")
          if suffix then
            maps["c" .. suffix] = lhs
          end
        end
        lifecycle.begin_keymap_scope(tabpage, "conflict-extra")
        for _, buf in ipairs({ s.original_bufnr, s.modified_bufnr }) do
          if buf and vim.api.nvim_buf_is_valid(buf) then
            for lhs, rhs in pairs(maps) do
              lifecycle.set_buf_keymap(tabpage, buf, "n", lhs, rhs, { remap = true, nowait = true, desc = "= " .. rhs })
            end
            -- c waits for its second key with no timeout (a slow cT would otherwise time out into change); other keys cancel.
            -- The ct/co... maps above stay for g? help.
            lifecycle.set_buf_keymap(tabpage, buf, "n", "c", function()
              local ok, key = pcall(vim.fn.getcharstr)
              local rhs = ok and maps["c" .. key]
              if rhs then
                vim.api.nvim_feedkeys(vim.keycode(rhs), "m", false)
              end
            end, { nowait = true, desc = "Accept (c + key)" })
          end
        end
        lifecycle.end_keymap_scope(tabpage, "conflict-extra")
      end
      -- g? help: list the pane-only extras (x/X, c*, c/C) beside the keys they repeat, when the current pane has them
      local extras = { view = { next_hunk = "c", prev_hunk = "C" }, conflict = { next_conflict = "x", prev_conflict = "X" } }
      for name, lhs in pairs(opts.keymaps.conflict) do
        local suffix = lhs:match("^<leader>c(.+)")
        if suffix then
          extras.conflict[name] = "c" .. suffix
        end
      end
      local help = require("codediff.ui.keymap_help")
      local toggle_help = help.toggle
      help.toggle = function(tabpage)
        local resolve, lifecycle = require("codediff.keymap.resolve"), require("codediff.ui.lifecycle")
        local key_list = require("codediff.keymap.normalize").key_list
        local all_keymaps, owns_keymap = resolve.all_keymaps, lifecycle.owns_keymap
        local bound = {}
        resolve.all_keymaps = function()
          local km = all_keymaps()
          for scope, actions in pairs(extras) do
            for name, key in pairs(actions) do
              if km[scope] and km[scope][name] and vim.fn.maparg(key, "n", false, true).buffer == 1 then
                bound[key] = true
                km[scope][name] = vim.list_extend(vim.list_slice(key_list(km[scope][name])), { key })
              end
            end
          end
          return km
        end
        lifecycle.owns_keymap = function(tp, key, ...)
          return bound[key] or owns_keymap(tp, key, ...)
        end
        local ok, err = pcall(toggle_help, tabpage)
        resolve.all_keymaps, lifecycle.owns_keymap = all_keymaps, owns_keymap
        if not ok then
          error(err, 0)
        end
      end
    end,
    opts = {
      highlights = {
        conflict_sign = "#ffb020", -- unresolved
        conflict_sign_resolved = "#8792a2",
        conflict_sign_accepted = "#39d98a",
        conflict_sign_rejected = "#ff5c75",
      },
      diff = {
        compact = true, -- fold unchanged regions by default; tc toggles
        conflict_result_position = "center", -- merge: incoming | result | current; tl moves result to the bottom
      },
      keymaps = {
        view = {
          quit = "q",
          toggle_explorer = "<Plug>(codediff-toggle-explorer)", -- * <leader>b; "\" in mini-files.lua focuses/hides
          focus_explorer = "<Plug>(codediff-focus-explorer)", -- * <leader>e
          next_hunk = "]c",
          prev_hunk = "[c",
          next_file = "]f",
          prev_file = "[f",
          diff_get = "do",
          diff_put = "dp",
          open_in_prev_tab = "gf",
          close_on_open_in_prev_tab = false,
          toggle_stage = "-",
          toggle_staged_view = "<Tab>", -- * gS (lazygit <tab>)
          stage_hunk = "<leader>ghs", -- * <leader>hs, same keys as gitsigns
          unstage_hunk = "<leader>ghu", -- * <leader>hu
          discard_hunk = "<leader>ghr", -- * <leader>hr
          hunk_textobject = "ih",
          align_move = "gm",
          toggle_layout = "tl", -- * t (frees the t motion); in a merge view: result bottom <-> center (see config)
          toggle_compact = "tc", -- * gc (frees comment)
          show_help = "g?",
        },
        explorer = {
          select = "<CR>",
          hover = "K",
          refresh = "R",
          toggle_view_mode = "`", -- * i (lazygit)
          stage_all = "S",
          unstage_all = "U",
          restore = "d", -- * X (lazygit; asks to confirm)
          toggle_changes = "gu",
          toggle_staged = "gs",
          fold_open = "zo",
          fold_open_recursive = "zO",
          fold_close = "zc",
          fold_close_recursive = "zC",
          fold_toggle = "za",
          fold_toggle_recursive = "zA",
          fold_open_all = "zR",
          fold_close_all = "zM",
        },
        history = {
          select = "<CR>",
          toggle_view_mode = "`", -- * i (lazygit)
          refresh = "R",
          fold_open = "zo",
          fold_open_recursive = "zO",
          fold_close = "zc",
          fold_close_recursive = "zC",
          fold_toggle = "za",
          fold_toggle_recursive = "zA",
          fold_open_all = "zR",
          fold_close_all = "zM",
        },
        conflict = {
          accept_incoming = "<leader>ct", -- theirs (left)
          accept_current = "<leader>co", -- ours (right)
          accept_both = "<leader>cb",
          discard = "<leader>cx", -- keep base
          accept_all_incoming = "<leader>cT",
          accept_all_current = "<leader>cO",
          accept_all_both = "<leader>cB",
          discard_all = "<leader>cX",
          next_conflict = "]x",
          prev_conflict = "[x",
          diffget_incoming = "2do",
          diffget_current = "3do",
        },
      },
    },
  },
}
