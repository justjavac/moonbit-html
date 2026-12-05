# HTML parser benchmarks

## Method

All implementations parse the same 157,021-byte Wikipedia page from `bobzhang/html_parser`'s JustHTML fixture corpus. The generated MoonBit string is shared before timing starts. `it.keep` consumes every result.

Measurements use `moon bench --release`; each reported time is the runner's mean for one complete operation on the page, not an amortized batch time. Parenthesized multipliers are relative to `justjavac/html` on the same backend.

Compared versions:

- `justjavac/html` 0.2.0 (this module)
- `moonbit-community/html` 0.2.4
- `bobzhang/html_parser` 0.2.3

`marianoguerra/html` and `Milky2018/html` were part of the comparison until their published releases were left behind by the toolchain: nightly no longer accepts their legacy JSON manifests. Their upstream repositories have already migrated, so they return as soon as new versions are published.

Environment: MoonBit nightly toolchain (0.1.20261204), Node.js 22 for the JS backend, measured in GitHub Actions on ubuntu-latest, windows-latest, and macos-latest. The tables below are from the ubuntu-latest run of 0.2.0 on `main` (run 47479651021); all three platforms are published as CI artifacts.

These libraries do not implement identical tree-construction semantics: `moonbit-community/html` performs WHATWG document construction and `bobzhang/html_parser` is a larger parser/sanitizer toolkit. The tables compare the same input operation, not feature-equivalent implementations.

## Parse

Mean time to parse the page and keep a result derived from its tree.

| Implementation | native | JS | Wasm |
| --- | ---: | ---: | ---: |
| **justjavac/html** | **206.90 µs** | **547.72 µs** | **508.52 µs** |
| justjavac/html mutable | 696.38 µs (3.4×) | 662.41 µs (1.2×) | 1.07 ms (2.1×) |
| moonbit-community/html | 107.56 ms (520×) | 32.52 ms (59×) | 135.87 ms (267×) |
| bobzhang/html_parser | 4.37 ms (21×) | 24.89 ms (45×) | 18.57 ms (37×) |

## Parse and stringify

Mean time to parse and serialize the complete document without edits.

| Implementation | native | JS | Wasm |
| --- | ---: | ---: | ---: |
| **justjavac/html** | **206.21 µs** | **558.54 µs** | **504.56 µs** |
| justjavac/html mutable | 698.49 µs (3.4×) | 668.64 µs (1.2×) | 1.08 ms (2.1×) |
| moonbit-community/html | 105.76 ms (513×) | 34.95 ms (63×) | 137.00 ms (272×) |
| bobzhang/html_parser | 7.85 ms (38×) | 39.29 ms (70×) | 28.45 ms (56×) |

The immutable serializer copies directly from the original source, while mutable mode materializes node states — the two modes have different tradeoffs.

## Read and query workloads

Additional `justjavac/html` workloads from the same run:

| Workload | native | JS | Wasm |
| --- | ---: | ---: | ---: |
| parse and read all attributes/text | 529.28 µs | 1.22 ms | 1.57 ms |
| precompiled ordinary selectors | 13.08 µs | 17.46 µs | 32.68 µs |
| structural selectors, 10 queries | 378.77 µs | 721.19 µs | 790.70 µs |
| ordinary selectors, mutable | 75.24 µs | 193.94 µs | 111.12 µs |
| structural selectors, mutable, 10 queries | 1.45 ms | 2.76 ms | 3.01 ms |

The `read all` row is where 0.2.0 moved most: 938.36 µs → 529.28 µs natively, 1.62 ms → 1.22 ms on JS, and 2.46 ms → 1.57 ms on Wasm. Almost all of that is `Element::attributes` returning a borrowed view instead of copying a map per element; the rest is the faster parse, which every row here includes. The structural rows also dropped because `:nth-child` reads the lazy sibling index instead of rescanning the children of each parent.

## Optimization comparison

The following are same-session native results before and after the first MoonBit-specific optimization pass. The input and benchmark runner are unchanged.

| Workload | Before | After | Change |
| --- | ---: | ---: | ---: |
| parse, immutable | 1.83 ms | 1.04 ms | 43.2% faster |
| parse, mutable | 2.09 ms | 1.37 ms | 34.4% faster |
| parse and read all attributes/text | 4.20 ms | 2.74 ms | 34.8% faster |
| precompiled ordinary selectors | 22.00 µs | 16.85 µs | 23.4% faster |
| structural selectors, immutable, 10 queries | 3.43 ms | 1.71 ms | 50.1% faster |
| structural selectors, mutable, 10 queries | 3.37 ms | 1.06 ms | 68.5% faster |

The second pass was measured by A/B alternation in a single session: baseline and optimized sources were swapped in place for three rounds per target, on workloads amplified 10–100× to stay above machine noise. Each entry is the median of the per-round optimized/baseline ratios; "within noise" means the rounds disagreed in direction.

| Workload | native | JS | Wasm |
| --- | ---: | ---: | ---: |
| parse | within noise | within noise | within noise |
| parse, mutable | within noise | 19% faster | 10% faster |
| parse and read all attributes/text | 23% faster | 20% faster¹ | 23% faster |
| precompiled ordinary selectors | 12% faster | within noise | within noise |
| structural selectors | 15% faster | within noise | 8% faster |
| mutable ordinary selectors | 41% faster | 13% faster | 32% faster |
| mutable structural selectors | 25% faster | 29% faster | within noise |

¹ The first A/B round exposed a JS-only regression: the bounded search called `String::indexOf` without an end, so entity checks on short text nodes scanned far into the rest of the document. It was replaced with a bounded `charCodeAt` scan; the 20% figure is from a focused four-round re-measurement after the fix.

The third pass targeted the two costs that dominate the remaining profiles: interning a tag name twice per element, and rescanning a parent's children for every `:nth-*` candidate. It was measured the same way — baseline and optimized sources swapped in place within one session — on an i7-13650HX Windows host. Native timings drift by up to 40% between runs on that machine, so the ratios below are from adjacent pairs; a further native round agreed in direction but drifted thermally.

| Workload | native | wasm-gc |
| --- | ---: | ---: |
| parse | 13% faster | 9% faster |
| parse, tag-dense input | 9% faster | within noise |
| parse, attribute-dense input | 22% faster | 15% faster |
| structural selector (`li:nth-child(2n+1)`) | 91% faster | 84% faster |
| tag-only selector | within noise | within noise |
| parse and read all attributes/text | within noise | 5% faster |

The two backends are reported because they are the ones the library ships for; JS is covered by the correctness suite only. The two columns come from separate A/B rounds, so the gap between them on the structural selector reflects run-to-run drift, not a backend effect — both show the same direction.

The three changes:

- Close tags compare the source slice against the open element names with `same_ascii` and intern only when that scan fails, so a well-formed document no longer interns every tag twice. Names are still interned in the rare case where ASCII case folding is not enough, e.g. `</foreignobject>` closing `<foreignObject>`.
- `:nth-*` without `of_type` reads a lazily built sibling index (`ranks` per node, `counts` per parent) instead of rescanning the parent's children for every candidate. The index costs one pass over the tree on the first structural query and nothing when no structural selector is used; `of_type` still scans, since a per-name rank would need a map per parent.
- Quoted attribute values are scanned directly for the first 32 code units and only fall back to the vectorized search for longer values, which removes a search call per attribute.

The retained optimizations are:

- Attribute pair and `Map` caches are allocated only on their first use, rather than for every potential node during parsing.
- Raw-text and doctype names are compared through `StringView` without temporary lowercase strings.
- Tag flags (void, raw text, foreign content) live in parallel slots of the intern table, so the parser reads name and flags in a single probe with no `Map` lookup.
- Source reads in hot loops use unchecked `unsafe_get` code-unit access where the surrounding loop already guarantees the bounds.
- `~=` and `|=` attribute selectors compare in place with `unsafe_range_equal` instead of allocating substrings and concatenated prefixes.
- `text()` performs a bounded entity precheck and copies clean spans with one `write_substring`, using the core library's bounded search on every target.
- Mutable queries push only element nodes on the DFS stack, build attribute maps on first use, and skip subtrees when the selector's candidate tags cannot match.
- Candidate tag lists are computed when a selector is compiled, not on every query.
- `:nth-*` and sibling combinators scan the parent's children directly without allocating and filtering sibling arrays; `:nth-child` and `:nth-last-child` then moved to the lazy sibling index described above.
- Single-code-unit searches delegate to the core library's `StringView::find` on every target; see "Search implementation" below.

Three experiments without stable gains were reverted: replacing checked array writes with `unsafe_set`, replacing the foreign-content `Bool?` with an integer state, and storing intern slots as `Array[String]` with an empty-string sentinel instead of `Array[String?]`. Two more were reverted after measuring the fourth pass: pre-sizing the `children()` array from a first count (array growth is not what that call costs — the per-child `Node` allocation is), and reserving the parse columns instead of filling them (`Array::make` of the initial capacity does not show up in the total). A sixth was reverted as redundant: lowercasing attribute names through a dedicated slice helper, because the core library's `String::to_lower` already returns the receiver unchanged when no uppercase code unit is present. Building the sibling index during the parse instead of lazily was also reverted: it cost 13% of parse time on tag-dense input, while the lazy build is free until a structural selector is used.

The remaining costs were object-model bound rather than fixable locally. A full `children()` walk of the fixture cost 292 µs on native but 39 µs on wasm-gc, and `mutable.parse` cost 708 µs against 329 µs for `parse`: both were dominated by one heap object per node, which the native allocator charges roughly an order of magnitude more for than the wasm-gc allocator.

The fourth pass therefore changed the API rather than the parser. `Element::attributes` returns a borrowed `Attributes` view over the cached pairs instead of a copied `Map`, and `Document::walk` / `Element::walk` move a `Cursor` over node ids, so a traversal allocates nothing per node. Both were measured within one session, old path against new path on the same document:

| Workload | native | wasm-gc |
| --- | ---: | ---: |
| read all attributes, view vs map copy | 736 µs vs 987 µs (−25%) | 843 µs vs 897 µs (−6%) |
| full tree walk, cursor vs `children()` | 86 µs vs 285 µs (−70%) | 10.2 µs vs 42.3 µs (−76%) |

The view wins more on native because a `Map` copy is one allocation per element plus one per entry; the cursor wins on both backends because it removes the per-node handle entirely. Packing the nine parse columns into one array remains untaken: it buys about 15% of parse time at the cost of the readable one-field-per-column layout.


## Search implementation

The parser used to ship a C stub (`find_native.c`) that searched single code units with runtime-detected AVX2, SSE2, and scalar fallbacks. It was added because the stable toolchain's Windows MSVC build of the core library's `StringView::find` was ~100× slower than its Linux build (505 µs vs 3.0 µs for a 64 Ki scan, measured in [mbt-indexof-bench](https://github.com/justjavac/mbt-indexof-bench)).

The nightly toolchain fixed that regression, and its core find is SIMD-accelerated on both the native and wasm targets (2–7 µs per 64 Ki scan on all three operating systems). The C stub and all per-target search code were therefore removed: every backend now uses the same pure-MoonBit call to the core library. The full cross-backend, cross-platform evidence lives in [mbt-indexof-bench](https://github.com/justjavac/mbt-indexof-bench).

The results above were measured after the removal: on the same Windows machine, native parse of this page dropped from 1.06 ms (stable toolchain with the C stub) to ~320 µs (nightly, pure MoonBit), and the ubuntu CI run above measures 206.90 µs — native is the fastest backend again.

## Reproduce

From the repository root, with Node.js on `PATH` for JS:

```sh
moon bench --target native --release -p justjavac/html-benchmark
moon bench --target js --release -p justjavac/html-benchmark
moon bench --target wasm --release -p justjavac/html-benchmark
```

`wikipedia.html` is the readable fixture; `fixture.mbt` is generated from it by `scripts/generate_benchmark_fixture.mbtx` so every backend receives identical input without file I/O in the timed region.

The tree and selector oracle fixtures under `scripts/oracles/` come from the upstream htmlparser2/css-select tests. `scripts/generate_tree_oracle_tests.mbtx` converts them into table-driven MoonBit assertions; the test suite itself does not need Bun or network access.
