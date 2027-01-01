/// Turns every feedback bundle of a game into one task of the todo app.
library;

export 'src/cli.dart' show runInbox;
export 'src/inbox.dart' show Importer, Outcome, Result, runOnce, runSettled;
export 'src/paths.dart' show Paths;
export 'src/task.dart' show Report, TaskDraft, buildTask;
export 'src/todo.dart' show McpTodo, TaskRef, Todo, TodoException;
export 'src/units.dart' show syncUnits;
