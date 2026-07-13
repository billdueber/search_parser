# ADR-001: OpenSearch Query DSL Transformer Design

## Status

Accepted

## Date

2026-07-08

## Context

The search parser produces a typed AST from user input.  A transformer is needed
that converts that AST into a valid OpenSearch `bool` query body ready to be
POSTed to an index.

The codebase already has a `Transformer` base class and two concrete subclasses
(`JSONStruct`, `SearchString`).  Both override one method per AST node type and
recurse via `transform(node)`.  The new transformer follows the same pattern.

Four design questions arose that are not resolved by the existing infrastructure:

1. **Unfielded node target** — `Term`, `Terms`, and `Phrase` nodes carry no field
   name.  A query cannot be constructed without knowing which field(s) to search.
2. **MultiClause semantics** — Adjacent independent clauses (e.g. `bill title:mike`)
   have no explicit boolean operator.  Their bool placement must be decided.
3. **Range query placement** — `FieldedRange` and `FieldedInequality` produce
   OpenSearch `range` queries, which are filters (no score contribution) and
   belong in `bool.filter`, not `bool.must`, when combined with AND.
4. **Field threading for compound fielded values** — `Fielded("title",
   AndNode(Term("bill"), Term("mike")))` requires the field name to reach the
   leaf `Term` nodes so they emit `match {title}` rather than `multi_match`.
   Instance-variable threading (`@current_field`) was considered but rejected
   (see Alternatives Considered).

## Decision

We introduce `Transformer::OpenSearchQuery` as a subclass of `Transformer`.

### Configuration

The transformer accepts `default_fields: [...]` at initialization.  Unfielded
leaf nodes (`Term`, `Terms`, `Phrase`) emit `multi_match` across that list.
Field names support OpenSearch boost notation (`"title^4"`).

```ruby
t = SearchParser::Transformer::OpenSearchQuery.new(
  default_fields: ["title^4", "description", "subject"]
)
body = t.transform(parser.parse("bill title:mike"))
# => { query: { bool: { should: [...], minimum_should_match: 1 } } }
```

### Node-to-query mapping

| AST node | OpenSearch construct | Notes |
|---|---|---|
| `Search` | `{ query: ... }` | Outer envelope |
| `Term` (unfielded) | `multi_match` best_fields | Uses `default_fields` |
| `Term` (fielded) | `match` | Via `transform_in_field` |
| `Terms` (unfielded) | `multi_match` best_fields, operator:or | Tokens joined with space |
| `Terms` (fielded) | `match` operator:or | Via `transform_in_field` |
| `Phrase` (unfielded) | `multi_match` type:phrase | Uses `default_fields` |
| `Phrase` (fielded) | `match_phrase` | Via `transform_in_field` |
| `Fielded` | Delegates to `transform_in_field` | No wrapper emitted |
| `AndNode` | `bool.must` + `bool.filter` | Range children hoisted to filter |
| `OrNode` | `bool.should` msm:1 | Range children stay in should |
| `NotNode` | `bool.must_not` | No positive criteria when used alone |
| `MultiClause` | `bool.should` msm:1 | Always emits minimum_should_match |
| `FieldedInequality` | `range` single bound | filter in AND; should in OR/MultiClause |
| `FieldedRange` | `range` gte+lte | Same hoisting rules |

### MultiClause semantics

MultiClause always produces `bool.should` with `minimum_should_match: 1`.  At
the root this is required for correctness (without it, an unscored document
could match).  In a nested position it is harmless and keeps behaviour
consistent.

### Range / filter hoisting

`FieldedRange` and `FieldedInequality` produce bare `{ range: { ... } }` hashes.
`and_transform` inspects each child: a child whose top-level key is `:range` is
a filter clause and goes into `bool.filter`; everything else goes into
`bool.must`.  In `or_transform` and `multi_clause_transform`, all children
(including ranges) go into `should` — hoisting a range to `filter` there would
change "either of these" into "this is required", which is wrong.

A standalone range at the root wraps itself: `{ bool: { filter: [range] } }`.

### Field threading via `transform_in_field`

`fielded_transform` delegates to a private `transform_in_field(field, node)`
method rather than setting instance state:

```ruby
def fielded_transform(node)
  transform_in_field(node.field, node.value)
end

def transform_in_field(field, node)
  case node
  when AST::Term
    { match:        { field => { query: node.value } } }
  when AST::Terms
    { match:        { field => { query: node.terms.join(" "), operator: "or" } } }
  when AST::Phrase
    { match_phrase: { field => { query: node.value } } }
  when AST::AndNode
    { bool: { must: [transform_in_field(field, node.left),
                     transform_in_field(field, node.right)] } }
  when AST::OrNode
    { bool: { should: [transform_in_field(field, node.left),
                       transform_in_field(field, node.right)],
              minimum_should_match: 1 } }
  when AST::NotNode
    { bool: { must_not: [transform_in_field(field, node.operand)] } }
  when AST::MultiClause
    { bool: { should: node.clauses.map { |c| transform_in_field(field, c) },
              minimum_should_match: 1 } }
  end
end
```

`Term`, `Terms`, and `Phrase` are pure value-bearers; they do not inspect any
state.  The field is explicit at every call site.

## Consequences

### Positive

- Field threading is visible in method signatures; no hidden state contract for
  future contributors to discover.
- `transform_in_field` is independently unit-testable: call it directly with any
  field name and any AST node, no setup required.
- Range queries are always in the semantically correct `bool` context without
  callers needing to think about it.
- The base `Transformer` class and the existing `JSONStruct` / `SearchString`
  subclasses are unchanged.

### Negative

- `transform_in_field` duplicates the dispatch logic of `transform` for the
  fielded subset of node types.  If a new node type is added to the AST,
  both methods must be updated.
- `minimum_should_match: 1` is always emitted on `MultiClause` and `OrNode`
  even when nested deep inside a `must` where it is technically redundant.

### Neutral

- `default_fields` must be provided at construction time; there is no per-call
  override.  Callers that need dynamic field sets must instantiate a new
  transformer.
- `FieldedRange` bounds are always treated as inclusive (`gte`/`lte`).  The
  parser's bracket syntax does not currently distinguish inclusive from
  exclusive bounds.

## Alternatives Considered

### `@current_field` instance variable

`fielded_transform` saves and restores a `@current_field` instance variable
(with an `ensure` block) and all leaf transforms check it.  This mirrors the
parser's `@inside_field_name` pattern.

Rejected because: the contract is invisible in method signatures; a missed
`ensure` or unexpected exception leaves stale state causing subsequent unfielded
terms to silently query the wrong field; it prevents concurrent use of a single
transformer instance; and leaf transforms become harder to test in isolation.

### Fielded as a wrapper node

`fielded_transform` emits a `bool` envelope and calls `transform(node.value)`,
relying on the child nodes to "know" they are inside a field context.

Rejected because: leaf nodes (`Term`, `Phrase`) are pure value-bearers and carry
no field information, so the wrapper must still thread the field into any
compound child (AndNode, OrNode, etc.) — the same threading problem as the
instance-variable approach, plus an unnecessary extra `bool` layer around
simple single-term fielded queries.

### Explicit `field:` argument on the public `transform` method

Change the base class signature to `transform(node, field: nil)` and propagate
the keyword argument through every recursive call.

Rejected because: it requires modifying the base `Transformer` class and both
existing subclasses for a concern that only applies to `OpenSearchQuery`.

## Diagram

```mermaid
flowchart TD
    S[Search] --> T["transform(root)"]
    T --> MC["MultiClause\nbool.should msm:1"]
    T --> AND["AndNode\nbool.must + bool.filter"]
    T --> OR["OrNode\nbool.should msm:1"]
    T --> NOT["NotNode\nbool.must_not"]
    T --> F["Fielded\ntransform_in_field(field, value)"]
    T --> TU["Term / Terms / Phrase\nmulti_match (default_fields)"]
    T --> RNG["FieldedRange / FieldedInequality\nrange clause"]
    F --> TIF["transform_in_field\nmatch / match_phrase / bool.*"]
```

## Open Questions

- **Exclusive range bounds** — The parser emits `FieldedRange` with `lower` and
  `upper` nodes but carries no bound-type metadata.  If exclusive bounds
  (`{A TO B}` in Lucene) are ever needed, the AST will need a `lower_exclusive`
  / `upper_exclusive` flag and `transform_in_field` updated accordingly.
- **Operator default for Terms in fielded context** — Currently `operator: "or"`.
  If callers want `AND` semantics for bare multi-word fielded searches (e.g.
  `title:bill dueber` requiring both terms), this will need a constructor option.

## Documentation Requirements

- The public API of `OpenSearchQuery.new(default_fields:)` must be documented in
  the class-level RDoc, including the `field^boost` notation and the fact that
  the array is required (no default).
- `docs/query_dsl_transformer_plan.md` is the authoritative node-mapping
  reference and must be kept in sync with any changes to the transformer.
