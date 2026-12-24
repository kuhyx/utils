import { describe, expect, it } from 'vitest'

// The Dart twin reads the same file, so the two stay the same.
import cases from '../../fuzzy_search/test/cases.json' with { type: 'json' }
import { fuzzyFilter, fuzzySearch } from './fuzzy.ts'

interface Case {
  readonly count?: number
  readonly first?: string
  readonly has?: string[]
  readonly only?: string[]
  readonly typed: string
  readonly why: string
}

const searches: Case[] = cases.search
const filters: Case[] = cases.filter

const SIGNS = 'abcxyz 0129,.-?!"\\(*[ąłżéя字\n'

describe.each([
  ['search', fuzzySearch, searches],
  ['filter', fuzzyFilter, filters],
] as const)('%s', (_name, find, rows) => {
  const findIn = (typed: string) => find(typed, cases.items, (item) => [item])

  it.each(rows)('$why: "$typed"', ({ count, first, has = [], only, typed }) => {
    const found = findIn(typed)
    expect(found).toEqual(only ?? found)
    expect(found[0]).toBe(first ?? found[0])
    expect(found).toHaveLength(count ?? found.length)
    expect(found).toEqual(expect.arrayContaining(has))
  })

  it('is never empty, whatever is typed', () => {
    for (let round = 0; round < 2000; round++) {
      const step = 1 + (round % 13)
      const typed = Array.from({ length: 1 + (round % 9) }, (_, at) =>
        SIGNS.charAt((round * 7 + at * step) % SIGNS.length),
      ).join('')
      expect(findIn(typed), typed).not.toHaveLength(0)
    }
  })

  it('leaves an empty list empty', () => {
    expect(find('a', [], () => [])).toEqual([])
  })

  it('takes an item with no text at all', () => {
    expect(find('x', [1], () => [null, undefined, ''])).toEqual([1])
  })
})

it('finds words that are in different texts of an item', () => {
  const people = [
    { name: 'Jan Nowak', town: 'Kalisz' },
    { name: 'Anna Nowak', town: 'Konin' },
  ]
  expect(fuzzySearch('anna konin', people, (one) => [one.name, one.town])[0]?.name).toBe('Anna Nowak')
})
