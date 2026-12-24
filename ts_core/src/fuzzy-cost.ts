/**
 * How far typed text is from a stretch of another text: a weighted edit
 * distance. Twin of `fuzzy_search/lib/src/cost.dart` and `keys.dart`.
 */

// What each slip costs; a wrong letter is 100, an exact match 0.
const MISSED = 60
const EXTRA = 70
const SWAPPED = 50
const NEAR = 50
const WRONG = 100
const DOUBLED = 30
const SPACE = 10

// Where the match lies. A whole word with one slip goes before a stretch from
// inside a longer word: `mago` is Mango before it is Jagoda.
const LATER_WORD = 10
const UNFINISHED_WORD = 12
const INSIDE_WORD = 65

const SOUND_ALIKE: ReadonlySet<string> = new Set(['ck', 'iy', 'kc', 'vw', 'wv', 'yi'])

/** Each row of keys, and how far it sits to the right of the letter q. */
const KEY_ROWS: readonly (readonly [string, number])[] = [
  ['1234567890', -0.5],
  ['qwertyuiop', 0],
  ['asdfghjkl', 0.25],
  ['zxcvbnm', 0.75],
]

const keys = KEY_ROWS.flatMap(([letters, shift], row) =>
  Array.from({ length: letters.length }, (_, at) => ({ letter: letters.charAt(at), row, x: at + shift })),
)

/** Pairs of letters that touch on the keyboard. */
const TOUCHING: ReadonlySet<string> = new Set(
  keys.flatMap((a) => {
    const near = keys.filter((b) => Math.abs(a.row - b.row) <= 1 && Math.abs(a.x - b.x) <= 1)
    return near.map((b) => a.letter + b.letter)
  }),
)

const swapCost = (letter: string, wanted: string): number => {
  if (letter === wanted) return 0
  const pair = letter + wanted
  return SOUND_ALIKE.has(pair) || TOUCHING.has(pair) ? NEAR : WRONG
}

/** What it costs that `letter`, which follows `before`, is only on one side. */
const skipCost = (letter: string, before: string, full: number): number => {
  if (letter === ' ') return SPACE
  return letter === before ? DOUBLED : full
}

/** What it costs to start the match at `text[start]`. */
const startCost = (text: string, start: number): number => {
  if (start === 0) return 0
  if (text.charAt(start - 1) === ' ') return LATER_WORD
  // Only the first letter is missed.
  return start === 1 ? MISSED : INSIDE_WORD
}

/** What it costs to end the match before `text[end]`. */
const endCost = (text: string, end: number): number =>
  end === text.length || text.charAt(end) === ' ' ? 0 : UNFINISHED_WORD

/** The cheapest way to read `typed` as some part of `text`; both are folded. */
export const alignCost = (typed: string, text: string): number => {
  let twoBack: number[] = []
  let last = Array.from({ length: text.length + 1 }, (_, at) => startCost(text, at))
  for (let read = 0; read < typed.length; read++) {
    const letter = typed.charAt(read)
    const before = typed.charAt(read - 1)
    const extra = skipCost(letter, before, EXTRA)
    let left = (last[0] ?? 0) + extra
    const row = [left]
    for (let end = 1; end <= text.length; end++) {
      const wanted = text.charAt(end - 1)
      const wantedBefore = text.charAt(end - 2)
      left = Math.min(
        (last[end - 1] ?? 0) + swapCost(letter, wanted),
        (last[end] ?? 0) + extra,
        left + skipCost(wanted, wantedBefore, MISSED),
      )
      const isSwapped = letter !== wanted && letter === wantedBefore && before === wanted
      if (isSwapped) left = Math.min(left, (twoBack[end - 2] ?? 0) + SWAPPED)
      row.push(left)
    }
    twoBack = last
    last = row
  }
  let best = Infinity
  for (const [end, cost] of last.entries()) best = Math.min(best, cost + endCost(text, end))
  return best
}
