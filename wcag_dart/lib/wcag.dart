/// Checks the pages of a website against WCAG 2.2 level AAA.
library;

export 'src/audit.dart' show Finding, View, auditPages, views;
export 'src/gate.dart' show runWcagGate;
export 'src/serve.dart' show FolderServer, pagesIn;
export 'src/settings.dart' show WcagSettings, loadWcag;
