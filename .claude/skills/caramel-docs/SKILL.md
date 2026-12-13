---
name: caramel-docs
description: How Caramel's documentation is shaped and worded. Use whenever writing, adding, changing or reviewing Caramel documentation, such as a guide, reference page, cookbook recipe, learning step or upgrade note in website/source/site.html.
---

# Writing a page in website/source/site.html

`CONTRIBUTING.md` (Writing) and `website/README.md` describe the site build and its checks. Every page is also rendered to `index.md` for agents: what only works visually is lost to them.

## The rules, applied to pages

1. Every fact has one page. Link to the page that states it; never copy it. Guides teach workflows; references list exact rules and APIs.
2. Every page follows its type, leading with a 1–2 sentence mental model and a minimal example before edge-case tables.
3. Nothing is claimed unless it ran. Cookbook badges state test coverage honestly; gaps are listed concisely.
4. Commands show expected output concisely (`# => ...` inline or a 1-sentence `expect(...)` line), not prose paragraphs.

## Page types, in section order

- **Learn** (`Learn / The Bookshelf path`): numbered steps (`01 · Verb the thing`) with `Terminal` snippets and concise output, `next()`.
- **Guide** (`Guides / Topic`): imperative task sections (rely on the sticky `"On this page"` outline rather than an in-body stage map), `What does not compile`, `Not covered yet`, `next()`.
- **Recipe** (`Cookbook / Category`): optional `tags()` only for draft/gap recipes, `Where the change goes` (`files()`), `Decide before you generate` when options alter output, `steps()`, status/caveat `note()` if needed, `next()`.
- **Reference** (`Reference / Component`): present-tense rule sections (`"Views escape text and attributes"`) with concise tables/examples, collapsible `Limits at a glance` (`limits()`), `next()`.
- **Current release**: `Upgrading to X.Y.Z` (breaking changes first), a compact breaking-changes table for recent `0.x` releases, and a link to `CHANGELOG.md` for older history.

## Anatomy & Helpers

- `heading(eyebrow, title, lede)`: 2–6 word title ending in a full stop, plus a 1-sentence lede. No coffee puns.
- `details(summary, body)`: wraps exhaustive refusal matrices, limits, and edge-case tables in `<details class="c-details">` so everyday reading stays clear while `index.md` preserves full detail.
- `expect(html)` or inline `# =>` comments: keep output concrete and short.
- `rules(rows)`: Condition | Outcome, starting outcomes with framework verbs (*fails compilation*, *refuses*, *answers 422*, *raises ArgumentError*) or `'ok'` for neutral paths.
- `limits(page, rows)`: collapses the full limits matrix into `<details>` under `#c-<page>-limits`.
- **Sections**: h2 only, `id="c-<page>-<topic>"`, short and stable.

## Voice

Short present-tense sentences, one thought each. Exact numbers and names. State what Caramel does and what the application must do. No marketing adjectives, softeners (`simply`, `easily`, `reasonably`, `be careful`, `you may want`), or inline ADR/CI runner chatter.

## Before publishing

- No hardcoded stale release numbers; use `RELEASE`.
- Fixture-backed pages (`spec/fixtures/pages/<key>/`) keep every fixture line verbatim in file order.
- `node website/build.mjs` and `node website/check.mjs` pass.
