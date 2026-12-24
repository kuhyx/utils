# Each part has one look

We draw each part in one way. You write the name from this list. The part then has the right look.

| Control | Look | Flutter | Web |
| --- | --- | --- | --- |
| Main action | gold fill, ink label, 48 px high, 8 px corner | `FilledButton` | `.btn-primary` |
| Other action | surface fill with a line | `OutlinedButton` | `<button>`; a link: `.btn` |
| Quiet action (Cancel, Undo) | gold label, no fill | `TextButton` | `.btn-quiet` |
| Dangerous action | danger fill, ink label | `FilledButton(style: AppButton.filled(AppButtonTone.danger))` | `.btn-danger` |
| Hit without looking (alarm, call) | 72 px high | `style: AppButton.big` | add `.btn-big` |
| One action for each of many things in view | 32 px high, 14 px label | `style: AppButton.small` | add `.btn-small` |
| Icon alone | 48 px square, muted icon | `IconButton` with a tooltip | `.icon-btn` with `aria-label` |
| Icon that is on | gold fill, ink icon | `IconButton.filled` | `.icon-btn` + `aria-pressed="true"` |
| Icon on a photo | dark scrim, light icon | `AppButton.filled(AppButtonTone.onImage)` | add `.on-image` |
| Floating button | 56 px, gold, 16 px corner; one per screen at most | `FloatingActionButton` | `.fab` |
| Card | one fill step, 12 px corner, no line, no shadow | `AppCard(onTap:, selected:)` | `.card` |
| Row in a list | 56 px, 16 px sides; picked = gold fill | `ListTile` | `.list-row` |
| Chip (filter, choice) | 32 px, 8 px corner; on = gold fill | `FilterChip`, `ChoiceChip`, `ActionChip` | `.chip` + `aria-pressed` |
| Status or count beside a thing | 16 % wash of the tone, normal text | `AppPill(label, tone:, icon:)`, `AppPill.icon(icon, label:)` | `.pill` + `.is-success` … |
| Unread count on an icon | danger dot with ink digits | `Badge` | `.badge` |
| One of 2 to 4 | segments, on = gold fill | `SegmentedButton` | `.segmented` |
| One of many | field with a menu | `DropdownMenu`, `DropdownButtonFormField` | `<select>` |
| Text field | 48 px, 8 px corner, raised fill with a line | `TextField` | `<input>`, `.field` around it |
| On or off at once | switch, on = gold | `Switch`, `SwitchListTile` | `<input type="checkbox" role="switch">` |
| Tick in a list or a form | 20 px box, on = gold with an ink tick | `Checkbox`, `CheckboxListTile` | `<input type="checkbox">` |
| Number on a line | 4 px track, 20 px gold thumb | `Slider` | `<input type="range">` |
| Progress | 4 px bar, or a ring when the end is unknown | `LinearProgressIndicator`, `CircularProgressIndicator` | `<progress>`, `.spinner` |
| Table | muted 14 px heads, one line under each row | `DataTable` | `<table>` |
| Dialog | 16 px corner, no shadow; quiet way out first, action last | `AlertDialog`, `confirmDestructive()` | `<dialog>` + `.actions` |
| Sheet | 16 px top corners, drag handle | `showModalBottomSheet` | `<dialog class="sheet">` |
| Menu | raised fill with a line, 48 px items | `PopupMenuButton`, `MenuAnchor` | `.menu` |
| Message in the page | full width, 56 px, wash of the tone | `AppBanner(text, tone:, icon:, action:)` | `.banner` + `.is-warning` … |
| Message that leaves | floating | `showToast()`, `showError()`, `showMark()` for an icon | `.toast` |
| Top bar | 56 px, the page's own fill, title at the start | `AppBar` | `.top-bar` |
| Bottom bar | 80 px, gold behind the current icon | `NavigationBar` | `.bottom-bar` + `aria-current` |
| Side bar | current place = gold fill | `NavigationRail`, `NavigationDrawer` | `.side-bar` + `aria-current` |
| Tabs | 48 px, gold line under the current one | `TabBar` | `.tabs` + `aria-selected` |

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

## You can keep this

| Case | Why |
| --- | --- |
| a gesture on a map, a canvas, a game board, a photo | it is not a button |
| colours of a chart, a map layer, a calendar | they are the content |
| a client's brand colours | the brand; take the shapes from `withAppComponents(theme)` |
