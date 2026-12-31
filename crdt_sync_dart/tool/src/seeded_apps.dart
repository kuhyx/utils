/// The apps with a desktop Firebase session of their own.
///
/// Kept by hand, not read from `~/.config`: a missing folder is just the case
/// that needs a session, so a scan would skip the app that needs it most.
/// Phone-only apps are left out. When you add one, search all of `~` for the
/// name given to `credential_store_for` / `credentialStoreFor`.
library;

const defaultApps = [
  'diet_guard',
  'wake_alarm',
  'screen_locker',
  'byox_ladder',
  'leetcode_guard',
  'todo',
  'home_guard',
  // The shared pools of utils, each with a headless timer.
  'freedays',
  'sickdays',
  // The daily backup in dufs-cloud.
  'firebase_backup',
  // digital-wellbeing/daily-limits.
  'daily_limits',
  'tutor',
  'sufler',
  // kartka/tools: the agent and the weekly source check.
  'kartka-agent',
  'kartka-source-eval',
  // todo/mcp, the MCP server.
  'todo-mcp',
  // pc-status/agent, a system service.
  'pc_status',
  // The HTTP bridges of rtdb_relay.
  'pacman_gui',
  'issue_dashboard',
];
