/// Small jobs for the free models behind the local OmniRoute gateway, and the
/// care of that gateway.
library;

export 'src/api.dart' show ApiException, comboName, hedging;
export 'src/ask.dart' show partsOf, runAsk;
export 'src/cli.dart' show runGateway;
export 'src/gateway.dart' show Gateway;
export 'src/hook.dart' show readAdvice, runCheckDir, runReadHook;
export 'src/privacy.dart' show Privacy, githubSlug, resolved, secretRefusal;
