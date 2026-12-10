-- Check or apply Neovim internals (Lazy plugins, Mason packages, Treesitter parsers) synchronously.
-- Loaded via `--cmd "lua dofile('.../bootstrap_nvim.lua')"` BEFORE init.lua so
-- it can intercept plugin setup hooks, then invoked via `bootstrap_nvim_run(mode)`.

local captured_ts_parsers = {}
local captured_mti_tools = {}
local real_ts_install = nil

local orig_require = _G.require
_G.require = function(modname, ...)
	local mod = orig_require(modname, ...)
	if modname == "nvim-treesitter" and type(mod) == "table" and not real_ts_install then
		real_ts_install = mod.install
		mod.install = function(parsers, ...)
			if type(parsers) == "table" then
				for _, p in ipairs(parsers) do
					table.insert(captured_ts_parsers, p)
				end
			elseif type(parsers) == "string" then
				table.insert(captured_ts_parsers, parsers)
			end
			-- Defer actual install until after Mason installs tree-sitter-cli.
			return { wait = function() end }
		end
	elseif modname == "mason-tool-installer" and type(mod) == "table" and not mod._bootstrap_wrapped then
		mod._bootstrap_wrapped = true
		local orig_setup = mod.setup
		mod.setup = function(opts, ...)
			if type(opts) == "table" and type(opts.ensure_installed) == "table" then
				for _, entry in ipairs(opts.ensure_installed) do
					local name = type(entry) == "table" and entry[1] or entry
					if type(name) == "string" then
						table.insert(captured_mti_tools, name)
					end
				end
			end
			-- Disable async auto-start; we install/update synchronously below.
			local patched = vim.tbl_extend("force", opts or {}, { run_on_start = false })
			return orig_setup(patched, ...)
		end
	end
	return mod
end

local function check_lazy_status()
	local lazy = orig_require("lazy")
	lazy.check({ wait = true, show = false, clear = false })
	local missing, outdated = {}, {}
	for _, p in ipairs(lazy.plugins()) do
		if not p._.installed then
			table.insert(missing, p.name)
		elseif p._.updates then
			table.insert(outdated, p.name)
		end
	end
	table.sort(missing)
	table.sort(outdated)
	return missing, outdated
end

local function collect_desired_mason_packages()
	local lazy = orig_require("lazy")
	lazy.load({
		plugins = {
			"nvim-lspconfig",
			"nvim-lint",
			"mason.nvim",
			"mason-lspconfig.nvim",
			"mason-tool-installer.nvim",
		},
	})

	local ml_settings = orig_require("mason-lspconfig.settings").current
	local ml_map = orig_require("mason-lspconfig.mappings").get_mason_map().lspconfig_to_package

	local desired, seen = {}, {}
	local function add(pkg_name)
		if pkg_name and not seen[pkg_name] then
			seen[pkg_name] = true
			table.insert(desired, pkg_name)
		end
	end

	for _, tool in ipairs(captured_mti_tools) do
		add(tool)
	end
	for _, server in ipairs(ml_settings.ensure_installed or {}) do
		local server_name = server:match("^([^@]+)")
		add(ml_map[server_name] or server_name)
	end
	return desired
end

local function refresh_mason_registry()
	local reg = orig_require("mason-registry")
	local refreshed = false
	reg.refresh(function()
		refreshed = true
	end)
	vim.wait(60000, function()
		return refreshed
	end, 100)
	return reg
end

local function check_mason_status(reg, desired)
	local missing, outdated, to_update = {}, {}, {}
	for _, name in ipairs(desired) do
		if not reg.is_installed(name) then
			table.insert(missing, name)
		else
			local ok, pkg = pcall(reg.get_package, name)
			if ok then
				local cur = pkg:get_installed_version()
				local lat = pkg:get_latest_version()
				if cur and lat and cur ~= lat then
					table.insert(outdated, name .. ":" .. cur .. "->" .. lat)
					table.insert(to_update, name)
				end
			end
		end
	end
	table.sort(missing)
	table.sort(outdated)
	return missing, outdated, to_update
end

local function install_mason_packages(reg, names)
	local pending = 0
	local failed = {}
	for _, name in ipairs(names) do
		local ok, pkg = pcall(reg.get_package, name)
		if not ok then
			table.insert(failed, name .. " (not in registry)")
		else
			local target = pkg:get_latest_version()
			pending = pending + 1
			local handle = pkg:install()
			handle:once("closed", vim.schedule_wrap(function()
				if not pkg:is_installed() or (target and pkg:get_installed_version() ~= target) then
					table.insert(failed, name)
				end
				pending = pending - 1
			end))
		end
	end

	local finished = vim.wait(600000, function()
		return pending == 0
	end, 250)
	if not finished then
		table.insert(failed, "TIMEOUT waiting for " .. tostring(pending) .. " Mason package(s)")
	end
	return failed
end

local function check_ts_status()
	if #captured_ts_parsers == 0 then
		return {}, {}
	end
	local ts_config = orig_require("nvim-treesitter.config")
	local ts_parsers = orig_require("nvim-treesitter.parsers")
	local info_dir = ts_config.get_install_dir("parser-info")

	local installed = {}
	for _, p in ipairs(orig_require("nvim-treesitter").get_installed()) do
		installed[p] = true
	end

	local missing, outdated = {}, {}
	for _, p in ipairs(captured_ts_parsers) do
		if not installed[p] then
			table.insert(missing, p)
		else
			local spec = ts_parsers[p]
			local wanted = spec and spec.install_info and spec.install_info.revision
			local rev_file = info_dir .. "/" .. p .. ".revision"
			if wanted and vim.fn.filereadable(rev_file) == 1 then
				local current = vim.trim(table.concat(vim.fn.readfile(rev_file), "\n"))
				if current ~= wanted then
					table.insert(outdated, p)
				end
			end
		end
	end
	table.sort(missing)
	table.sort(outdated)
	return missing, outdated
end

function _G.bootstrap_nvim_run(mode)
	local desired_mason = collect_desired_mason_packages()
	local reg = refresh_mason_registry()
	local mason_missing, mason_outdated, mason_to_update = check_mason_status(reg, desired_mason)
	local ts_missing, ts_outdated = check_ts_status()

	if mode == "check" then
		local lazy_missing, lazy_outdated = check_lazy_status()
		local result = {
			changed = (#lazy_missing + #lazy_outdated + #mason_missing + #mason_outdated + #ts_missing + #ts_outdated) > 0,
			lazy = { missing = lazy_missing, outdated = lazy_outdated },
			mason = { missing = mason_missing, outdated = mason_outdated },
			treesitter = { missing = ts_missing, outdated = ts_outdated },
		}
		io.write("BOOTSTRAP_JSON:" .. vim.json.encode(result) .. "\n")
		vim.cmd("qa!")
		return
	end

	-- apply_tools: runs in a fresh Neovim process after Lazy updates have already landed on disk.
	local mason_work = vim.list_extend(vim.deepcopy(mason_missing), mason_to_update)
	if #mason_work > 0 then
		local failed = install_mason_packages(reg, mason_work)
		if #failed > 0 then
			io.stderr:write("Mason install/update failed: " .. table.concat(failed, ", ") .. "\n")
			vim.cmd("cquit 1")
			return
		end
	end

	ts_missing, ts_outdated = check_ts_status()
	if #ts_missing > 0 and real_ts_install then
		local task = real_ts_install(ts_missing)
		if task and task.wait then
			task:wait(600000)
		end
	end
	if #ts_outdated > 0 then
		local task = orig_require("nvim-treesitter").update(ts_outdated)
		if task and task.wait then
			task:wait(600000)
		end
	end

	local still_missing = check_ts_status()
	if #still_missing > 0 then
		io.stderr:write("Treesitter parser install failed: " .. table.concat(still_missing, ", ") .. "\n")
		vim.cmd("cquit 1")
		return
	end

	io.write("APPLY_TOOLS_OK\n")
	vim.cmd("qa!")
end
