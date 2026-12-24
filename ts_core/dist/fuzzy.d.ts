type TextsOf<T> = (item: T) => readonly (null | string | undefined)[];
/**
 * The `items` that match `typed`, the best first, slips of the finger
 * included. `textsOf` gives the texts of an item to look in.
 *
 * Never empty unless `items` is: with no real match it holds the closest item.
 * With nothing typed it holds every item, in the order of the list.
 */
export declare const fuzzySearch: <T>(typed: string, items: readonly T[], textsOf: TextsOf<T>) => T[];
/**
 * The `items` that match `typed`, in the order of the list: for lists the user
 * sorts, or whose sums are shown.
 *
 * Slips of the finger count only when no item holds the words as typed. Never
 * empty unless `items` is: with no real match it holds the closest item.
 */
export declare const fuzzyFilter: <T>(typed: string, items: readonly T[], textsOf: TextsOf<T>) => T[];
export {};
//# sourceMappingURL=fuzzy.d.ts.map