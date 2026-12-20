local data = vim.fn.stdpath('data')
local lazypath = data .. '/lazy/lazy.nvim'
if not vim.uv.fs_stat(lazypath) then
  local lockfile = vim.fn.stdpath('config') .. '/lazy-lock.json'
  local lock = vim.json.decode(table.concat(vim.fn.readfile(lockfile), '\n'))
  local commit = (lock['lazy.nvim'] or {}).commit
  assert(type(commit) == 'string' and #commit == 40 and commit:match('^%x+$'),
    'Missing or invalid lazy.nvim commit in ' .. lockfile)

  -- Only publish a complete checkout. An interrupted install can retry on startup.
  vim.fn.mkdir(data .. '/lazy', 'p')
  local tmp = assert(vim.uv.fs_mkdtemp(data .. '/lazy-bootstrap-XXXXXX'))
  local function git(step, args)
    local output = vim.fn.system(vim.list_extend(
      { 'env', '-u', 'GIT_DIR', '-u', 'GIT_WORK_TREE', '-u', 'GIT_INDEX_FILE', 'git' }, args))
    if vim.v.shell_error ~= 0 then
      vim.fn.delete(tmp, 'rf')
      error('lazy.nvim ' .. step .. ' failed: ' .. output)
    end
  end
  git('clone', { 'clone', '--filter=blob:none', '--no-checkout',
    'https://github.com/folke/lazy.nvim.git', tmp })
  git('checkout', { '-C', tmp, 'checkout', '--detach', commit })
  local ok, err = vim.uv.fs_rename(tmp, lazypath)
  if not ok then
    vim.fn.delete(tmp, 'rf')
    assert(vim.uv.fs_stat(lazypath), err)
  end
end
vim.opt.rtp:prepend(lazypath)
require('lazy').setup('plugins')  -- load every file in lua/plugins/
