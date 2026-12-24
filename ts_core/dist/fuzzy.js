/**
 * Search a list by typed text: forgives slips of the finger, never empty.
 * Twin of the Dart package `fuzzy_search`; both are tested on its
 * `test/cases.json`.
 */
import { alignCost } from "./fuzzy-cost.js";
const OTHER_WORD_ORDER = 30;
/** The cost per typed letter up to which an item counts as a match. */
const LIMIT = 25;
/** Letters that Unicode does not take apart into a plain one and a mark. */
const PLAIN = {
    æ: 'ae',
    đ: 'd',
    ı: 'i',
    ł: 'l',
    ø: 'o',
    œ: 'oe',
    ß: 'ss',
};
/**
 * Lower case with no marks, and one space for anything but letters and
 * digits, so `sliwka` finds `Śliwka`.
 */
const fold = (text) => {
    const plain = text
        .toLowerCase()
        .normalize('NFD')
        .replaceAll(/\p{M}+/gu, '')
        .replaceAll(/[ßæøđıłœ]/gu, (letter) => PLAIN[letter] ?? letter);
    return plain.replaceAll(/[^\p{L}\p{N}]+/gu, ' ').trim();
};
const sumOf = (costs) => {
    let sum = 0;
    for (const cost of costs)
        sum += cost;
    return sum;
};
/** Scores items against what was typed; undefined when nothing was. */
const scorer = (typed, textsOf) => {
    const raw = typed.trim().toLowerCase();
    if (raw === '')
        return;
    const query = fold(typed);
    const words = query.split(' ');
    const textsIn = (item) => textsOf(item).filter((text) => typeof text === 'string');
    /** Whether the item holds what was typed: as it is, or each of its words. */
    const isExact = (item) => {
        const texts = textsIn(item);
        if (texts.some((text) => text.toLowerCase().includes(raw)))
            return true;
        const folded = texts.map((text) => fold(text));
        return query !== '' && words.every((word) => folded.some((text) => text.includes(word)));
    };
    const costOf = (item) => {
        // Nothing but signs was typed, so there are no letters to compare.
        if (query === '')
            return 0;
        const folded = textsIn(item).map((text) => fold(text));
        if (folded.length === 0)
            folded.push('');
        const closest = (part) => Math.min(...folded.map((text) => alignCost(part, text)));
        const inOrder = closest(query);
        if (words.length === 1)
            return inOrder;
        const anyOrder = OTHER_WORD_ORDER + sumOf(words.map((word) => closest(word)));
        return Math.min(inOrder, anyOrder);
    };
    const hitOf = (item) => ({ cost: costOf(item), isExact: isExact(item), item });
    return { hitOf, isExact, limit: LIMIT * query.length };
};
/**
 * The `items` that match `typed`, the best first, slips of the finger
 * included. `textsOf` gives the texts of an item to look in.
 *
 * Never empty unless `items` is: with no real match it holds the closest item.
 * With nothing typed it holds every item, in the order of the list.
 */
export const fuzzySearch = (typed, items, textsOf) => {
    const score = scorer(typed, textsOf);
    return score === undefined ? [...items] : items
        .map((item) => score.hitOf(item))
        .toSorted((a, b) => a.cost - b.cost)
        .filter((hit, place) => place === 0 || hit.isExact || hit.cost < score.limit)
        .map((hit) => hit.item);
};
/**
 * The `items` that match `typed`, in the order of the list: for lists the user
 * sorts, or whose sums are shown.
 *
 * Slips of the finger count only when no item holds the words as typed. Never
 * empty unless `items` is: with no real match it holds the closest item.
 */
export const fuzzyFilter = (typed, items, textsOf) => {
    const score = scorer(typed, textsOf);
    if (score === undefined)
        return [...items];
    const exact = items.filter((item) => score.isExact(item));
    if (exact.length > 0)
        return exact;
    const hits = items.map((item) => score.hitOf(item));
    const close = hits.filter((hit) => hit.cost < score.limit);
    if (close.length > 0)
        return close.map((hit) => hit.item);
    const least = Math.min(...hits.map((hit) => hit.cost));
    return hits.filter((hit) => hit.cost === least).slice(0, 1).map((hit) => hit.item);
};
//# sourceMappingURL=fuzzy.js.map