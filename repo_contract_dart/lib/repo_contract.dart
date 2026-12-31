/// The gate that every repo of kuhy passes, and the tools around it.
library;

export 'src/agent_ready_gate.dart' show runAgentReadyGate;
export 'src/bootstrap.dart' show runBootstrap;
export 'src/check.dart' show runRepoContract, violations;
export 'src/hook_sync.dart' show runHookSync;
export 'src/install.dart' show runInstall;
export 'src/one_word.dart' show runOneWord;
export 'src/one_word_hook.dart' show runOneWordHook;
export 'src/sweep.dart' show runSweep;
