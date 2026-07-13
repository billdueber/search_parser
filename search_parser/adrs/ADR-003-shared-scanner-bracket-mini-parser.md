# ADR-003: Shared-Scanner Bracket Mini-Parser for Fielded Values

## Status

Proposed

## Date

2026-07-09

## Context

The parser currently tokenizes the entire input up front, and the top-level lexer treats `[` and `]` as globally special characters. That makes bracket characters visible to the main grammar even when they are only meaningful after a valid `field:` prefix.

This has two consequences:

- Brackets outside a fielded context can trigger parse failures even though they should be treated as plain characters inside WORD tokens.
- The parser has to reason about bracket syntax in the same token stream as ordinary terms, which makes the grammar noisier than it needs to be.

The desired behaviour is narrower:

- `field:[...]` is the only place where brackets are syntactic.
- Outside that context, bracket characters are inert and should stay attached to adjacent WORD text.
- The bracket parser should be isolated, and it should reuse the same scanner position as the main parser rather than syncing two independent scans.

A `field:` probe already exists in the parser. The open design question is how to make bracket handling live only in that fielded sub-language without complicating the top-level grammar.

## Decision

We use a shared-scanner, fielded-only mini-parser for bracketed values.

### High-level shape

- The parser becomes streaming/on-demand rather than tokenizing the entire input into a fixed array first.
- The main scanner (`@scanner`, a `StringScanner` instance) is shared by the top-level parser and the bracket mini-parser — both are methods on the same `Parser` instance.
- `[` and `]` are removed from the main lexer's special-token path entirely; the `LBRACKET` and `RBRACKET` token types are eliminated.
- Word regex changes from `/[^\s()\[\]:<>]+/` to `/[^\s():<>]+/`, absorbing brackets into WORD tokens in ordinary text.
- Brackets are only consumed at the character level by `parse_fielded_bracket`, invoked from `parse_fielded_value` after `field:`.
- If the next non-whitespace character after `field:` is not `[`, `parse_fielded_value` routes to the existing non-bracket dispatch (PHRASE, WORD, LPAREN) — no mini-parser is entered at all.

### Behavioural contract

- `title:[bill dueber]` — bracket mini-parser takes over after the colon, returns a Fielded node.
- `title: [bill dueber]` — whitespace between `:` and `[` is skipped before the `[` check; same result.
- `hello [bill dueber] world` — parsed as ordinary terms; `[bill` and `dueber]` remain WORD content.
- The main parser never sees bare LBRACKET or RBRACKET tokens.

### Lookahead buffer

The existing `peek_at(1)` call in `field_prefix_ahead?` requires two-token lookahead (WORD + COLON). With on-demand tokenization, `@tokens` array and `@pos` integer are replaced by a fixed 2-slot ring buffer `@buf`. `peek` returns `@buf[0]`; `peek_at(1)` returns `@buf[1]`; `advance` shifts the buffer and fills the vacated slot by calling `scan_token`. No other lookahead depth is needed anywhere in the current grammar.

### Pseudocode

```ruby
def parse_fielded_value(field_name)
  # After COLON has been consumed, the scanner may be sitting on whitespace.
  # Skip it before inspecting the next raw character.
  @scanner.skip(/\s*/)
  if @scanner.peek(1) == "["
    parse_fielded_bracket(field_name)
  elsif peek&.type == :PHRASE
    AST::Fielded.new(field_name, AST::Phrase.new(expect(:PHRASE)))
  elsif peek&.type == :LPAREN
    advance
    inner = parse_multi_clause
    expect(:RPAREN)
    AST::Fielded.new(field_name, inner)
  elsif peek&.type == :WORD
    AST::Fielded.new(field_name, parse_term_run)
  else
    raise ExpectedFieldValueError
  end
end

def parse_fielded_bracket(field_name)
  # Drive @scanner directly — no token dispatch.
  @scanner.skip(/\[/)          # consume '['
  @scanner.skip(/\s*/)
  if @scanner.match?(/<=|>=|[<>]/)
    op = @scanner.scan(/<=|>=|[<>]/)
    value = scan_until_bracket_close(field_name)
    @scanner.skip(/\]/)
    AST::FieldedInequality.new(field_name, op, value)
  else
    left = scan_bracket_terms(field_name)   # stops at TO or ]
    if @scanner.match?(/TO\b/)
      @scanner.skip(/TO/)
      @scanner.skip(/\s*/)
      right = scan_bracket_terms(field_name)
      @scanner.skip(/\]/)
      AST::FieldedRange.new(field_name, combine(left), combine(right))
    else
      @scanner.skip(/\]/)
      AST::Fielded.new(field_name, combine(left))
    end
  end
  # Refill the lookahead buffer — @scanner advanced without going through scan_token.
  refill_buf
end
```

### Scanner contract

The bracket mini-parser does not create a second scanner. `parse_fielded_bracket` is a method on the same `Parser` instance and operates directly on `@scanner`. When it returns, `@scanner` is positioned immediately after the closing `]`. Because direct scanner advances bypass the lookahead buffer (`@buf`), `parse_fielded_bracket` must call `refill_buf` before returning so subsequent `peek`/`advance` calls see correct tokens.

### Word-token contract outside fielded context

Brackets are not special unless the parser has already recognized a valid field prefix and explicitly called `parse_fielded_bracket`. Outside that path the lexer never sees `[` or `]` as delimiters; they are absorbed into adjacent WORD tokens by the changed word regex.

## Consequences

### Positive

- Bracket syntax is scoped to the one place it matters: after `field:`.
- The parser no longer has to recover from bare `[` and `]` tokens in ordinary text.
- Shared scanning removes the need to synchronize two independent scanners.
- The bracket parser can use character-level logic and preserve accurate offsets.
- The design matches the semantic model: bracketed search is a sub-language of fielded search, not a top-level construct.

### Negative

- This is a larger refactor than a simple parser patch because the tokenizer becomes streaming/on-demand.
- The parser needs a small lookahead buffer instead of a prebuilt token array.
- The bracket parser and the main parser now share one scanner contract, so mistakes in scanner advancement can break parsing in subtle ways.
- This decision does not by itself solve the colon red-herring case; that remains a separate parser concern.

### Neutral

- Outside fielded context, `[bill dueber]` intentionally remains two terms: `[bill` and `dueber]`.
- The implementation shifts bracket handling from a global token concern to a local sub-parser concern.
- Existing bracket-focused tests will need to be updated to reflect the new lexer and scanner model.

## Alternatives Considered

### Keep batch tokenization and add token recovery

Leave the current upfront token array in place and teach the top-level parser to ignore or normalize unexpected bracket tokens.

Rejected because: this keeps bracket syntax visible everywhere and makes the main grammar responsible for recovery logic that belongs to the fielded bracket sub-language.

### Re-scan the input with a second scanner for bracket parsing

Keep the top-level tokenizer as-is and let the mini-parser create its own scanner slice after `field:`.

Rejected because: maintaining two scanners is fragile; character offsets and advancement have to be synchronized manually.

### Treat bracket characters as ordinary WORD characters everywhere

Simply remove brackets from the special-token path and never add a mini-parser.

Rejected because: the lexer runs before the parser has any context, so it cannot know whether a `[` it is scanning sits in a field-value position or in ordinary text. Without a mini-parser invoked only after a confirmed `field:` prefix, there is no way to distinguish `title:[...]` (structured) from `hello [world]` (literal). The lexer change alone is a prerequisite for the chosen approach, not a standalone solution.

### Fix the bracket failures purely in `parse_primary`

Add recovery branches so the top-level parser skips bare bracket tokens when it encounters them.

Rejected because: it treats the symptom, not the boundary. Brackets would still be globally special in the main grammar.

## Diagram

```mermaid
flowchart TD
    A[Input] --> B["@scanner StringScanner"]
    B --> C["scan_token fills @buf"]
    C --> D["Word regex: no brackets special\n(brackets absorbed into WORD -- lexer property)"]
    C --> E[Top-level parser]
    E --> F{Valid field prefix?}
    F -- no --> G[Normal term parsing]
    F -- yes --> H["parse_fielded_value:\nskip ws, check @scanner.peek(1)"]
    H -- "not '['" --> I["Phrase / WORD / LPAREN dispatch"]
    H -- "'['" --> J["parse_fielded_bracket\ndrives @scanner directly"]
    J --> K["Fielded / FieldedRange / FieldedInequality AST"]
```

Note: WORD tokens absorbing bracket characters is a lexer property applied to all input; it is not a consequence of taking the non-fielded parse path.

## Open Questions

- Should the bracket mini-parser expose raw character positions in its error messages, or adapt to the current token-style error format (type + value + pos)? Recommendation: keep the same `Token`-style error shape and construct a synthetic token from `@scanner.pos` so error-handling callers need no changes.
- The `Token` struct and the `tokenize` helper will no longer exist after the refactor. Decide whether to keep `Token` as a value object for the lookahead buffer or inline the struct. Recommendation: keep `Token` — it is used throughout error messages and removing it is unnecessary churn.

## Documentation Requirements

- Update parser docs to explain that bracketed syntax is only recognized after a valid field prefix.
- Document that bracket characters are inert outside fielded search and remain part of ordinary WORD tokens.
- Add or update parser tests covering both cases:
  - fielded bracket expressions
  - ordinary input containing brackets as literal text
