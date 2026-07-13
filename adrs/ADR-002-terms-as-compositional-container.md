# ADR-002: `Terms` as a Compositional Array of `Term | Phrase`

## Status

Proposed

## Date

2026-07-08

## Context

The AST contains three literal leaf nodes: `Term` (single value string), `Phrase` (quoted value string), and `Terms` (multi-word run). The current `Terms` holds `Array<String>`, making it structurally inconsistent with the rest of the AST — every other node is a `Node` subclass, but `Terms` wraps raw strings. This means:

- `Term("hello")` and `Terms(["hello", "world"])` are sibling types with different internal shapes, not a parent/child relationship.
- `Transformer#transform` must dispatch to three separate `case` branches (`term_transform`, `phrase_transform`, `terms_transform`) for literal content.
- There is no uniform way to iterate over all literal children of a node: `Terms` yields strings, `Term` yields a single string, `Phrase` yields a single string.
- Extending the AST with new leaf types (e.g., `RegexTerm`, `WildcardTerm`) would require adding yet another top-level `case` branch.

A more radical alternative — banning bare `Term` and `Phrase` entirely and always wrapping them in `Terms` — was considered but rejected because `FieldedRange` and `FieldedInequality` bounds are intrinsically single-valued and wrapping them in `Terms` would be pure boilerplate with no semantic benefit.

The decision is to take the middle ground: make `Terms` compositional (hold `Array<Term | Phrase>`), but keep `Term` and `Phrase` as valid standalone leaf nodes.

## Decision

`Terms` shall hold `Array<Term | Phrase>` instead of `Array<String>`. All existing node types (`Term`, `Phrase`, `Terms`) remain valid leaf nodes in the `case` dispatch of `Transformer#transform`; no node is forced inside a wrapper.

### Before

```ruby
# Terms holds raw strings
class Terms < Node
  attr_reader :terms

  def initialize(terms)
    @terms = terms  # Array<String>
  end

  def to_s
    terms.join(" ")
  end
end
```

### After

```ruby
# Terms holds AST nodes
class Terms < Node
  attr_reader :terms

  def initialize(terms)
    @terms = terms  # Array<Term | Phrase>
  end

  def to_s
    terms.map(&:value).join(" ")
  end
end
```

### `parse_term_run` change

```ruby
# Before: returns Term or Terms (with strings)
def parse_term_run
  terms = [parse_term]
  while (peek&.type == :WORD || peek&.type == :HYPHEN) && !field_prefix_ahead?
    terms << parse_term
  end
  terms.size == 1 ? AST::Term.new(terms.first) : AST::Terms.new(terms)
end

# After: always wraps in Terms (with Term nodes)
def parse_term_run
  terms = [AST::Term.new(parse_term)]
  while (peek&.type == :WORD || peek&.type == :HYPHEN) && !field_prefix_ahead?
    terms << AST::Term.new(parse_term)
  end
  AST::Terms.new(terms)
end
```

This means `parse_term_run` **always returns a `Terms` node**, even for a single word. The distinction between single-term and multi-term runs is preserved via `terms.size` rather than node type.

### `Terms` node in the tree

```ruby
# Before
parser.parse("hello world")  # => Search(Terms(["hello", "world"]))
parser.parse("hello")        # => Search(Term("hello"))

# After
parser.parse("hello world")  # => Search(Terms([Term("hello"), Term("world")]))
parser.parse("hello")        # => Search(Terms([Term("hello")]))
```

### `combine_terms` / `collect_all_until_rbracket` changes

These methods produce `Term` or `Phrase` nodes for bracket expressions. No change to their output — they already produce proper AST nodes. But where they return a single node directly (not wrapped in `Terms`), that remains valid:

```ruby
# combine_terms currently returns Term or Phrase — unchanged
def combine_terms(pairs, field_name)
  if pairs.size == 1
    type, val = pairs.first
    type == :PHRASE ? AST::Phrase.new(val) : AST::Term.new(val)
  else
    AST::Phrase.new(pairs.map(&:last).join(" "))
  end
end
```

### Transformer dispatch

The `case` in `Transformer#transform` keeps all three branches:

```ruby
when AST::Term
  term_transform(node)
when AST::Phrase
  phrase_transform(node)
when AST::Terms
  terms_transform(node)
```

But `terms_transform` now maps over child nodes instead of raw strings:

```ruby
# Before
def terms_transform(node)
  node.terms.join(" ")  # strings
end

# After
def terms_transform(node)
  node.terms.map { |t| transform(t) }.join(" ")
end
```

## Consequences

### Positive

- **Compositional consistency**: `Terms` now holds `Node` objects like every other container. `Term` and `Phrase` are actual children, not an unrelated parallel structure.
- **Uniform visitor pattern**: A generic tree walker can treat all containers uniformly — `Terms#terms`, `MultiClause#clauses`, `AndNode#left`/`#right` all yield `Node` objects.
- **Extensibility**: New leaf types (e.g., `RegexTerm`, `WildcardTerm`) become valid children of `Terms` with no container changes needed. The `Transformer` gains one new `case` branch, not a new container.
- **Single-term runs are explicit**: `Terms([Term("hello")])` clearly signals "this was a term run of length 1" — the distinction previously encoded as `Term` vs `Terms` is now `terms.size == 1` vs `terms.size > 1`, which is more transparent.
- **`FieldedRange`/`FieldedInequality` remain clean**: Range bounds stay as bare `Term` or `Phrase` — no unnecessary wrapper.

### Negative

- **Breaking change**: Any code accessing `Terms#terms` and treating elements as strings must be updated. This affects `SearchString` transformer (`.join(" ")` → `.map(&:value).join(" ")`) and `JSONStruct` transformer (`.terms` now contains node objects, not strings).
- **`Terms#to_s` semantics shift**: `Terms#to_s` previously returned the raw string form. Now it must map over children. Callers relying on the string representation still get the same output, but the internal path changes.
- **`parse_term_run` always returns `Terms`**: Previously a single term returned a bare `Term` node, which meant `case` branches could match it directly. Now every unfielded word run produces a `Terms` wrapper, even for single words. The `Term` node still exists (used in `combine_terms` and range bounds), but `parse_term_run` never produces it bare.
- **Transformer implementations must handle `Terms` wrapping a single child**: `terms_transform` now iterates and delegates to `transform(t)` — which dispatches to `term_transform` or `phrase_transform`. The output is the same, but the indirection is new.

### Neutral

- **`Term` node retains its `value` accessor**: `Term` still holds a raw string. `Terms#terms` returns `Array<Term | Phrase>`, each of which has a `value` accessor. The interface is consistent.
- **`Phrase` node is never wrapped in `Terms`** by `parse_term_run` (phrases are parsed at the tokenizer level, not inside `parse_term`). However, a `Phrase` could appear inside `Terms` if future grammar rules place it there (e.g., a bracketed expression containing a phrase). The type union `Array<Term | Phrase>` explicitly allows this.

## Alternatives Considered

### Always wrap `Term` and `Phrase` inside `Terms`

Ban bare `Term` and `Phrase` entirely. Every literal appears inside `Terms([...])`, even range bounds: `FieldedRange("date", Terms([Term("2023")]), Terms([Term("2024")]))`.

Rejected because: `FieldedRange` and `FieldedInequality` bounds are intrinsically single-valued. The `Terms` wrapper adds structural depth with no semantic purpose. A consumer rendering a range bound must unwrap `Terms → Term → value` instead of `Term → value`. The uniformity gain does not justify the ergonomic loss for these nodes.

### Keep `Terms` as `Array<String>` (status quo)

No change to `Terms`. The inconsistency between `Terms` (strings) and every other container (nodes) remains.

Rejected because: the inconsistency creates a maintenance burden — every transformer must know that `Terms` content is raw strings while every other node type must be dispatched through `transform()`. Adding new leaf types requires parallel changes to both `Term`/`Phrase` handling and `Terms` handling. The status quo is untidy without a cost-benefit justification.

### Eliminate `Terms` entirely, always build `AndNode` chains

Replace `Terms(["hello", "world"])` with `AndNode(Term("hello"), Term("world"))` — i.e., make adjacency compile to explicit boolean AND.

Rejected because: it conflates the parser's representation of adjacency with the search engine's interpretation of that adjacency. The decision of whether adjacent terms mean AND, OR, or something else (proximity, phrase) belongs in the transformer, not the AST. The AST should preserve the user's raw grouping.

## Diagram

```mermaid
classDiagram
    class Node {
        +to_s() String
    }
    class Term {
        +value: String
    }
    class Phrase {
        +value: String
    }
    class Terms {
        +terms: Array~Term | Phrase~
    }
    class FieldedRange {
        +field: String
        +lower: Term | Phrase
        +upper: Term | Phrase
    }
    class FieldedInequality {
        +field: String
        +operator: String
        +value: Term | Phrase
    }

    Node <|-- Term
    Node <|-- Phrase
    Node <|-- Terms
    Node <|-- FieldedRange
    Node <|-- FieldedInequality
    Terms o-- Term : contains
    Terms o-- Phrase : contains
    FieldedRange --> Term : lower
    FieldedRange --> Phrase : lower
    FieldedRange --> Term : upper
    FieldedRange --> Phrase : upper
    FieldedInequality --> Term : value
    FieldedInequality --> Phrase : value
```

## Open Questions

- **`Terms#to_s` with mixed children**: Currently `Phrase#to_s` wraps in quotes (`"hello"`) while `Term#to_s` is bare (`hello`). If `Terms` ever holds a `Phrase` child, `Terms#to_s` must decide whether to preserve the quote wrapping. The current implementation uses `.map(&:value)` which strips quotes — this is correct for search-string reconstruction but may surprise callers who expect `Terms([Phrase("a b")]).to_s` to produce `"a b"` (bare) rather than `"\"a b\""` (quoted). The `SearchString` transformer handles quoting explicitly; `Terms#to_s` is a convenience method.
- **`JSONStruct` transformer output shape**: The `terms_transform` currently emits `{ type: "terms", terms: ["hello", "world"] }`. After the change, `terms` will be an array of node objects that must be recursively transformed. The output key `terms` will now hold `Array<Hash>` (recursive transform results) rather than `Array<String>`. Downstream consumers of the JSON output must be checked.

## Documentation Requirements

- Document `Terms#terms` as `Array<Term | Phrase>` in the class-level RDoc.
- Update the `Terms` section of any AST overview docs (e.g., `docs/ast.md` or similar) to reflect the compositional type.
- Call out the breaking change in the CHANGELOG: `Terms#terms` now returns nodes, not strings.