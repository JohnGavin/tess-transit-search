# 0050: the FAQ page by topic, a contents list with popups, tables that use their width, and body text that scales

Written before any code (2026-12-23), from the owner's report on the public dashboard's FAQ page. A plan only: nothing was
built or run to write it. Files were read at origin/main (`VERSION` 0.1.26). Plan 0049 is on another open branch.

## The owner's report

1. The FAQ should be grouped by topic and ordered by importance, with a contents list of the questions at the top, each an
   embedded link, with a popup on hover that adds context where that is appropriate.
2. The "How do we know these numbers are right?" table has a compressed middle column and is therefore long. The same for
   any similar table.
3. The body text is too small next to the headings, and the A+ button enlarges many things (table contents) but not the
   running text of the answers, the page's lead sentence or the question headings' answers.

## Order of work

D first, then C, then A, then B (the owner's order of annoyance); the commits follow the same sequence after the plan and
the tests.

## Part D: text size (diagnosis first)

- Premise: `html { font-size: var(--fs-base) }` and A- / A+ (`dashboard/lib/textsize.js`) change `--fs-base`. Every size
  that is a rem multiple of it should move together. Something that sets running text in a unit that does not follow the
  root, or a floor, may pin it. Nothing is assumed: the cause is read from a rendering engine.
- Diagnosis: build the artifact and the site; for the page lead, a question heading, an answer paragraph, a table cell and a
  table head read the computed `font-size` at the default and after 1, 2 and 3 presses of A+ and of A-, in both builds, and
  in the artifact also inside a host skeleton that sets its own `body` size (the artifact is shown inside a host page that
  supplies a skeleton; the project's browser check stands in for it with a bare page). The rule that pins the text is
  quoted with its selector and file.
- Fix through the existing type tokens only (one place, no new literal sizes): every text role follows A- / A+; at the
  default, body text is not smaller than table-cell text and a question heading is modestly larger than the body; the 16 px
  floor still holds at the smallest setting.
- The same tokens drive every page, so Sector, Models and Glossary are measured too and reported.
- Regression test, browser level (extends `scripts/check_artifact_browser.mjs`): after A+ the computed size of an FAQ answer
  paragraph, the page lead, a heading and a table cell each increase; after A- each decreases (until the floor); at the
  default the body is at least the table cell. A grep of the CSS is not a test of this. It is run first against the
  unfixed build (red recorded), then against the fixed one.

## Part C: tables

- Reproduce first: in the rendering engine at desktop width measure each column of the checks table and the table's width
  against its container, before and after.
- Fix in CSS (a generated class only if needed): a table uses the width of its container; short fixed-content columns (a
  PASS or FAIL result) are as wide as their content and do not wrap; the free-text column takes the rest. Every similar table
  of the FAQ page and of the other generated prose pages (Models, glossary examples) is listed with a verdict. The large
  sortable `table.data` tables are changed only if they show the same defect. A table never makes the page scroll sideways;
  it scrolls inside its own box, as now.

## Part A: topics

- `faq/faq.yml` gets a `topics:` list (id, title, order by position) and a `topic:` field on every question; the order of
  the questions in the file inside a topic is their order. Question ids and anchors do not change. A test fails for a
  question with no topic, a question naming an unknown topic, and a topic with no question.
- Before changing the order, check what depends on it: the quiz (`R/faq_quiz.R`, `quiz/`), permalinks (`#faq-...`),
  `faq/outdated_baseline.txt`, the artifact's hash routing (`#faq`), the tests.
- The proposed topics and their order, and the reason for the order, go in the PR body for the owner to change. The
  answers are not rewritten.

## Part B: contents list with popups

- At the top of the page, a contents list grouped by topic; each entry is a link to the question's anchor on the same page
  (the artifact's hash routing is read first so `#faq` is not broken).
- An optional `context:` field per question in `faq/faq.yml` (one or two plain sentences) is the popup text. It appears on
  hover and on keyboard focus and is reachable by touch. The project's existing popup mechanism for glossary term links is
  reused, not a second one. Numbers in these texts come through the existing `faq/values.json` placeholders, terms link to
  the glossary, and the typed-number gate keeps failing a typed literal.
- The popup obeys the type scale and both colour themes.

## Tests

1. The topic structure test (above), red before the structure exists.
2. The contents list: every question appears once, under its topic, with a link whose target exists; the context text has no
   typed number.
3. The browser check of Part D, plus a real hover and a real keyboard focus on a contents entry that make the popup visible,
   and a click that scrolls to the question.
4. The width of the checks table's columns, measured in the browser.
5. The existing FAQ, quiz, dashboard-artifact, README-structure and unit-wording tests, the Node unit tests, and the
   artifact layout and contrast checks, run again; their output before and after is reported.

## Out of scope

- The known failure of the artifact layout check and the missing tab-scroll snippet (present before this change; not made
  worse, reported before and after).
- `quarto render README.qmd`, which fails in the Nix shell for a missing package.
- New FAQ questions, rewriting answers, any analysis, any download, publishing the dashboard.

## Merge class

The change touches `dashboard/` sources, a live public surface: the owner's "merge". The version is raised to 0.1.27; other
open pull requests also claim it and the merge order reconciles them.

## Dated notes

Nothing above this heading is edited except by a dated revision section.

### 2026-12-23: quiz links no longer follow the page order

Part A regrouped the FAQ, and the quiz named "the first FAQ answer in page order that links the term", so three term questions
(`light-curve`, `median`, `sector`) moved to `light-curve-size`. Owner instruction: reordering or regrouping the FAQ must not
change which answer a quiz question points to. Fix: `quiz/quiz.yml` holds `term_faq`, the stored FAQ answer of each glossary term
that more than one answer links; `R/faq_quiz.R` reads it and never uses page position. The build stops on an unknown term, an
unknown answer, an answer that does not link the term, and a term with several answers and no stored choice
(`quiz_term_faq_problems()`). The stored choices are the answers `origin/main` produced, so every quiz link equals main's; the
only change in `quiz/quiz.json` against main is the hash of the words file. Tests: `tests/testthat/test-quiz-faq-link.R`
(permuted FAQ order on the fixture and on the real source; the four problem kinds).
