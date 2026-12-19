# AGENTS.md

## Local Checks
- Lint Ansible roles: `ansible-lint roles/<role>` (or `ansible-lint roles/<role>/tasks/<file>.yml`)

## Live VM Testing (`.pinhole/` / `pinhole` MCP)
- End-to-end role runs and tests run inside the VirtualBox Kubuntu 24.04 VM (`test-workstation-kubuntu-24.04`) via the `pinhole` MCP server (`.pinhole/manifest.yaml`).
- `pinhole` MCP tools (`vm_status`, `vm_start`, `vm_start_full_install`, `vm_rerun`, `vm_test`, `vm_exec`, `vm_snapshot`, `vm_savestate`, `vm_poweroff`, `vm_screenshot`) are lazy-loaded; check `<mcp_servers>` / tool schemas and invoke via `call_mcp_tool`.
- Typical VM test loop for a role change:
  1. `vm_status` (and `vm_start` if not running)
  2. `vm_rerun` with `roles: ["<role>"]` (async; syncs repo and runs `./install`, logs in `output/rerun.{log,err,exit}`)
  3. `vm_test` with `roles: ["<role>"]` (runs `roles/<role>/tests/*`, logs in `output/test.{log,exit}`)
  4. Use `vm_exec` for ad-hoc checks or `vm_screenshot` for GUI verification.
  5. `vm_savestate` or `vm_poweroff` when finished if appropriate.
