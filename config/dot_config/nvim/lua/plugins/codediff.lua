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

-- Merge view scroll sync. CodeDiff binds the result pane with native scrollbind, which matches line numbers,
-- but the result has no filler lines, so it drifts past every block whose size differs from the inputs.
-- Instead, unbind the result and map toplines through a line diff (the two inputs stay natively bound).
local merge_diffs, merge_expected = {}, {}

-- Diff hunks from buffer a to buffer b, recomputed only when either buffer changes
local function merge_hunks(a, b)
  local key = a .. ":" .. b
  local tick = vim.b[a].changedtick .. ":" .. vim.b[b].changedtick
  local cached = merge_diffs[key]
  if not cached or cached.tick ~= tick then
    local function text(buf)
      return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n") .. "\n"
    end
    cached = { tick = tick, hunks = vim.text.diff(text(a), text(b), { result_type = "indices" }) }
    merge_diffs[key] = cached
  end
  return cached.hunks
end

-- Line x of buffer a -> corresponding line of buffer b; a line inside a changed block maps into b's block
local function merge_map(hunks, x)
  local delta = 0
  for _, h in ipairs(hunks) do
    local sa, ca, sb, cb = h[1], h[2], h[3], h[4]
    if x < (ca == 0 and sa + 1 or sa) then
      break
    end
    local a1, b1 = ca == 0 and sa + 1 or sa + ca, cb == 0 and sb + 1 or sb + cb
    if x < a1 then
      return cb == 0 and b1 or math.min(sb + x - sa, b1 - 1)
    end
    delta = b1 - a1
  end
  return x + delta
end

local function merge_set_topline(win, buf, line)
  line = math.max(1, math.min(line, vim.api.nvim_buf_line_count(buf)))
  vim.api.nvim_win_call(win, function()
    vim.fn.winrestview({ topline = line, topfill = 0 })
  end)
  merge_expected[win] = vim.fn.line("w0", win)
end

-- Bring the other merge panes to the scrolled one: an input moves the result, the result moves both inputs.
-- scrolled = WinScrolled's windows; nil forces a sync from the current (right) pane.
local function merge_sync(tabpage, scrolled)
  local s = require("codediff.ui.lifecycle").get_session(tabpage)
  if not (s and s.result_win and vim.api.nvim_win_is_valid(s.result_win)) then
    return
  end
  local panes = { s.original_win, s.modified_win, s.result_win }
  for _, w in ipairs(panes) do
    if not vim.api.nvim_win_is_valid(w) then
      return
    end
  end
  vim.wo[s.result_win].scrollbind = false
  -- Ignore panes this function moved itself; prefer the focused pane, else any pane that scrolled
  local moved = {}
  if not scrolled then
    merge_expected, scrolled = {}, { [s.modified_win] = true }
  end
  for _, w in ipairs(panes) do
    if scrolled[w] and merge_expected[w] ~= vim.fn.line("w0", w) then
      moved[w] = true
    end
  end
  local driver = moved[vim.api.nvim_get_current_win()] and vim.api.nvim_get_current_win()
    or (moved[s.result_win] and s.result_win)
    or (moved[s.modified_win] and s.modified_win)
    or (moved[s.original_win] and s.original_win)
  if not driver then
    return
  end
  local res_buf = s.result_bufnr
  local top = vim.fn.line("w0", driver)
  if driver == s.result_win then
    for _, w in ipairs({ s.original_win, s.modified_win }) do
      local buf = vim.api.nvim_win_get_buf(w)
      merge_set_topline(w, buf, merge_map(merge_hunks(res_buf, buf), top))
    end
  else
    merge_set_topline(s.result_win, res_buf, merge_map(merge_hunks(vim.api.nvim_win_get_buf(driver), res_buf), top))
  end
  merge_expected[driver] = top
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
  merge_sync(tabpage)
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
      -- Align the result once CodeDiff registers it (merge opened, or another conflicted file selected)
      local lifecycle = require("codediff.ui.lifecycle")
      local set_result = lifecycle.set_result
      lifecycle.set_result = function(tabpage, ...)
        set_result(tabpage, ...)
        vim.schedule(function()
          merge_sync(tabpage)
        end)
      end
      vim.api.nvim_create_autocmd("WinScrolled", {
        group = vim.api.nvim_create_augroup("codediff_merge_scroll", { clear = true }),
        callback = function()
          local scrolled = {}
          for win in pairs(vim.v.event) do
            if tonumber(win) then
              scrolled[tonumber(win)] = true
            end
          end
          merge_sync(vim.api.nvim_get_current_tabpage(), scrolled)
        end,
      })
    end,
    opts = {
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
