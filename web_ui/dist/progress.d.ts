/**
 * How far a wait is: a bar, with its steps and times beneath. The Dart twin is
 * `AppProgress` in design_system.
 *
 *   <app-progress steps="Read,Sort,Save" at="1"></app-progress>
 *   <script type="module" src="progress.js"></script>
 *
 * `at` is the step that runs, from 0. `value` (0 to 1) says how much is done
 * when the steps do not. With neither, the bar moves. It counts the time
 * itself, from when it is put on the page. In a button, where no words fit, use
 * `<progress class="is-small"></progress>`.
 */
/** `seconds` as a person reads it: `7 s`, `2 min 5 s`. */
export declare function waitTime(seconds: number): string;
//# sourceMappingURL=progress.d.ts.map