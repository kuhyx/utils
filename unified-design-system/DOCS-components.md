# Each part has one look

We draw each part in one way. You write the name from this list. The part then has the right look.

| Control | Look | Flutter | Web |
| --- | --- | --- | --- |
| Main action | gold fill, ink label, 32 px high, 14 px label, 8 px corner | `FilledButton` | `.btn-primary` |
| Other action | surface fill with a line | `OutlinedButton` | `<button>`; a link: `.btn` |
| Quiet action (Cancel, Undo) | gold label, no fill | `TextButton` | `.btn-quiet` |
| Dangerous action | danger fill, ink label | `FilledButton(style: AppButton.filled(AppButtonTone.danger))` | `.btn-danger` |
| Icon alone | 48 px square, muted icon | `IconButton` with a tooltip | `.icon-btn` with `aria-label` |
| Icon that is on | gold fill, ink icon | `IconButton.filled` | `.icon-btn` + `aria-pressed="true"` |
| Main or dangerous action, icon alone | the same square, in the fill of that button | `IconButton.filled(style: AppButton.filled(tone))` | `.icon-btn.btn-primary`, `.icon-btn.btn-danger` |
| Icon on a photo | dark scrim, light icon | `AppButton.filled(AppButtonTone.onImage)` | add `.on-image` |
| Floating button | 56 px, gold, 16 px corner; one per screen at most | `FloatingActionButton` | `.fab` |
| Card | one fill step, 12 px corner, no line, no shadow | `AppCard(onTap:, selected:)` | `.card` |
| Row in a list | 56 px, 16 px sides; picked = gold fill | `ListTile` | `.list-row` |
| Chip (filter, choice) | 32 px, 8 px corner; on = gold fill | `FilterChip`, `ChoiceChip`, `ActionChip` | `.chip` + `aria-pressed` |
| Status or count beside a thing | 16 % wash of the tone, normal text | `AppPill(label, tone:, icon:)`, `AppPill.icon(icon, label:)` | `.pill` + `.is-success` … |
| Unread count on an icon | danger dot with ink digits | `Badge` | `.badge` |
| One of 2 to 4 | segments, on = gold fill | `SegmentedButton` | `.segmented` |
| One of many | field with a menu | `AppMenuField` | `<select>` |
| Text field | 48 px, 8 px corner, raised fill with a line | `TextField` | `<input>`, `.field` around it |
| On or off at once | switch, on = gold | `Switch`, `SwitchListTile` | `<input type="checkbox" role="switch">` |
| Tick in a list or a form | 20 px box, on = gold with an ink tick | `Checkbox`, `CheckboxListTile` | `<input type="checkbox">` |
| One of a few, in a form | 20 px ring, gold dot | `RadioListTile`, `Radio` | `<input type="radio">` |
| Face or first letter of a person | circle | `CircleAvatar` | none |
| Number on a line | 4 px track, 20 px gold thumb | `Slider` | `<input type="range">` |
| Slider with marks | same look; spans of color in the track | `AppSliderMarks(marks:, child: Slider)` | none |
| Progress | 4 px bar, or a ring when the end is unknown | `LinearProgressIndicator`, `CircularProgressIndicator` | `<progress>`, `.spinner` |
| Table | muted 14 px heads, one line under each row | `DataTable` | `<table>` |
| Dialog | 16 px corner, no shadow; quiet way out first, action last | `AlertDialog`, `confirmDestructive()` | `<dialog>` + `.actions` |
| Sheet | 16 px top corners, drag handle | `showModalBottomSheet` | `<dialog class="sheet">` |
| Sheet that stays on the page | same look; a drag or a tap on the handle moves it | `AppSheet` | none |
| Menu | raised fill with a line, 48 px items | `PopupMenuButton`, `MenuAnchor` | `.menu` |
| Message in the page | full width, 56 px, wash of the tone | `AppBanner(text, tone:, icon:, action:)` | `.banner` + `.is-warning` … |
| Message that leaves | floating | `showToast()`, `showError()`, `showMark()` for an icon | `.toast` |
| Top bar | 56 px, the page's own fill, title at the start | `AppBar` | `.top-bar` |
| Bottom bar | 80 px, gold behind the current icon | `NavigationBar` | `.bottom-bar` + `aria-current` |
| Side bar | current place = gold fill | `NavigationRail`, `NavigationDrawer` | `.side-bar` + `aria-current` |
| Tabs | 48 px, gold line under the current one | `TabBar` | `.tabs` + `aria-selected` |
| Content that takes a tap (a tile, a line, a map key) | no box of its own, 8 px corner on the press | `AppTap(onTap:, label:)`; `onLongPress` alone leaves the tap to the page | `.tap`, also on a `<tr>` |
| Photo, cover, thumbnail | 8 px corner; picked = gold line | `AppPhoto(onTap:, selected:)` | `.photo` |
| Photo over the whole screen | dark in both themes | `showPhoto()` | `<dialog class="viewer">` |
| Place to drop a file | dashed line, 12 px corner; gold while a file is over it | none | `.drop-zone` + `.is-on` |
| Part that folds | 48 px head | `ExpansionTile` | `<details>` |
| Strip from edge to edge | one fill step, no corner | `AppPanel` | `.top-bar`, `.side-bar` |
| Code, a log, a result set | raised fill, 8 px corner, monospace | `AppWell`, `AppWell.code()` | `<pre>`, `.well`, `.mono` |
| Quote | 3 px line at the start, gold or the colour of the category | `AppQuote(tone:, color:)` | `<blockquote>`, `.quote`, `.card.has-tone` |
| Dot | 8 px | `AppDot(tone:, color:, hollow:)` | `.dot` + `.is-hollow` |
| Dots of a few pages or steps | gold = on | `AppPageDots(upTo:)` | none |
| Pin on a map | 2 px line, digits or an icon | `AppPin(color:)` | none |
| Day of a calendar, tile of a wall or a floor | colour of the day; picked = gold; a tile has a line | `AppDayCell` | none |
| Key of a pad | digit, function or action | `AppKey(kind:)` | none |
| Chat message | gold = mine, 16 px corner | `AppBubble(mine:)` | none |
| Action that you hold | fills while you hold it | `AppHoldButton` | none |
| Number with less and more | two icon buttons, the number between them | `AppStepper` | `.stepper` |
| Colour field | 56 x 48 px | none | `<input type="color">` |
| Share of a whole | 4 px bar | `LinearProgressIndicator` | `.bar` |
| Tooltip | raised fill with a line, 14 px text | `Tooltip` | `.tooltip` |
| Nothing here yet | muted text in the middle | `EmptyState` | `.empty` |
| Table that sorts, sticks, picks | arrow in the head; picked = gold row | `DataTable` | `aria-sort`, `.sticky-head`, `aria-selected` |

## Keys show a gold ring

The part you reach with keys gets a gold ring.
The ring is `2 px` wide and sits `1 px` out.
Each `Button` draws it, and so does each `Chip`.
A `Checkbox` and `AppCard(onTap:)` draw it too.
Touch does not show it.
You can drop a ring of your own.
These draw no ring: `ListTile`, `Switch`, `Radio`, `Slider` and `TabBar`.
`SegmentedButton`, `PopupMenuButton` and `NavigationBar` draw no ring too.
`NavigationRail` and `NavigationDrawer` show only a soft wash.

## You can use this

| In the code now | Use |
| --- | --- |
| `Container` with a fill and a corner | `AppCard`, or `AppPill` for a small label |
| `InkWell` or `GestureDetector` around such a box | `AppCard(onTap:)`, `ListTile` or a button |
| `styleFrom`, `ButtonStyle`, `shape:`, `elevation:`, a local fill | nothing: the theme has it |
| a CSS rule with a colour, corner, height, font or shadow for a part | nothing: `components.css` has it |
| a CSS rule that only places a part (margin, grid, width) | keep it |

## You can set the `color:` of some parts

A chart, a map line or a group can have its own `color:`.
You set it on `AppPill`, `AppDot`, `AppQuote`, `AppPin` or `AppDayCell`.
You use `--tone` and `.has-tone` on the web.
A client can set the shared names in `:root`.
You can draw a chart or a game board with `CustomPaint` or `<canvas>`.

## No app has a look of its own

`repo_contract/component_styles.py` holds the check.
It reads the code of each app at each commit.
You can not turn it off.
You must first add a new part to the shared code.
