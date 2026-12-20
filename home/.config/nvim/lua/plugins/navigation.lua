return {
  {
    'stevearc/oil.nvim',
    opts = { view_options = { show_hidden = true } },
    keys = { { '<leader>e', '<cmd>Oil<cr>', desc = 'File Browser' } },
  },
  {
    'folke/snacks.nvim',
    priority = 1000,
    init = function()
      local function definitions()
        Snacks.picker.lsp_definitions()
      end
      vim.api.nvim_create_autocmd({ 'LspAttach', 'LspDetach' }, {
        callback = function(event)
          local clients = vim.lsp.get_clients({ bufnr = event.buf, method = 'textDocument/definition' })
          for _, client in ipairs(clients) do
            -- LspDetach fires before the departing client leaves the buffer.
            if event.event ~= 'LspDetach' or client.id ~= event.data.client_id then
              vim.keymap.set('n', 'gd', definitions, { buffer = event.buf, desc = 'Goto Definition' })
              return
            end
          end
          for _, map in ipairs(vim.api.nvim_buf_get_keymap(event.buf, 'n')) do
            if map.lhs == 'gd' and map.callback == definitions then
              vim.keymap.del('n', 'gd', { buffer = event.buf })
            end
          end
        end,
      })
    end,
    lazy = false,
    opts = {
      picker = { enabled = true },
      notifier = { enabled = true },
      input = { enabled = true },
    },
    keys = {
      { '<leader>f', function() Snacks.picker.files() end, desc = 'Find Files' },
      { '<leader>s', function() Snacks.picker.grep() end,  desc = 'Search Text' },
      { '<leader>b', function() Snacks.picker.buffers() end, desc = 'Buffers' },
    },
  },
}

