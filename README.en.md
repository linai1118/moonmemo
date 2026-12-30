# MoonMemo — Spaced-Repetition Flashcard Engine

[![check](https://github.com/linai1118/moonmemo/actions/workflows/stable_check.yml/badge.svg)](https://github.com/linai1118/moonmemo/actions/workflows/stable_check.yml)

- **Package registry**: [linai1118/moonmemo on mooncakes.io](https://mooncakes.io/docs/linai1118/moonmemo)
- **Source**: [github.com/linai1118/moonmemo](https://github.com/linai1118/moonmemo)
- **Live demo**: [linai1118.github.io/moonmemo](https://linai1118.github.io/moonmemo/) (static demo replica; the MoonBit library is the source of truth for the algorithms)
- **中文**: [README.md](README.md)

MoonMemo is a spaced-repetition review engine written in
[MoonBit](https://www.moonbitlang.com), built for final-exam review:
turn short-answer questions into a deck, draw cards, self-grade, and let
SM-2 / FSRS-4.5 schedule the next review. Wrong answers go to a wrong-book
automatically.

## Features

- **Import**: txt/Markdown Q&A text, cloze cards auto-generated from
  **bold** text in Markdown notes, Anki TSV, CSV (RFC 4180 state machine),
  JSON (hand-written recursive-descent parser; the only lossless format
  preserving full SM-2 + FSRS state), plus format auto-detection
  (`Deck::from_any`)
- **Scheduling**: SM-2 and FSRS-4.5 side by side; seeded reproducible draws
- **Exam tools**: sprint plan to an exam date (same-source FSRS simulation,
  minimum daily quota by binary search), mock exam with smart paper
  assembly, timed answering, per-topic error attribution and remedial plan
- **Insight**: forgetting-curve sampling and exact inverse
  (days until retrievability hits a target), leech detection (4 levels,
  default threshold 8 as in Anki), deck health score and stage layers,
  distribution stats with quartiles, grade distribution, study streaks,
  knowledge-map heatmap with next-topic recommendation, card quality audit
- **Organization**: tags, keyword search (multi-term AND), multi-deck
  collections, merge and front-side deduplication
- **CLI**: `moon run cmd/main -- help` (demo/stats/health/retention/
  leech/grades/tags/search/export/version)
- **Web demo**: static interactive page in `docs/` — flip, grade, preview
  FSRS/SM-2 intervals, forgetting curve, wrong-book drills, paste import

## Install

Requires the MoonBit toolchain (moonc >= 1.0.0-rc3).

```bash
moon add linai1118/moonmemo
```

Or clone and run the demo and tests:

```bash
git clone https://github.com/linai1118/moonmemo
cd moonmemo
moon run cmd/main
moon test
```

## Example

Verified by `moon test` (`mbt check`):

```mbt check
///|
test "import, draw, review and stats" {
  let deck = @moonmemo.Deck::from_text(
    "Q: What is a primary key?\nA: An attribute that uniquely identifies a record.\n---\nQ: What is a foreign key?\nA: An attribute referencing another relation's primary key.\n",
  )
  inspect(deck.size(), content="2")
  match deck.draw(0, 42) {
    Some(card) => card.review(4, 0)
    None => fail("expected a due card")
  }
  let stats = deck.stats(0)
  inspect(stats.total, content="2")
  inspect(stats.reviewed, content="1")
}
```

## Tests

134 tests, all passing on wasm / wasm-gc / js / native
(`moon test --target all`), covering parsers, both schedulers,
import/export round-trips, exam simulation, insight analytics and
regression cases.

## Algorithms

SM-2 by Piotr Wozniak (1987). FSRS-4.5 (Ye et al., 2023) with published
default weights: stability S, difficulty D, retrievability
R(t,S) = (1 + 19/81 · t/S)^(-1/2); initial difficulty
D0(G) = w4 - (G - 3) · w5 (Good = 5.1618), mean-reverting difficulty
update without the FSRS-5 damping term.

## License

Apache-2.0
