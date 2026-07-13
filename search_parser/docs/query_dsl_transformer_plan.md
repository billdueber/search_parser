# OpenSearch Query DSL Transformer — Design Plan

## Overview

`Transformer::OpenSearchQuery` follows the same structure as `Transformer::JSONStruct`: it
inherits from `Transformer`, overrides each `*_transform` method, and returns a Ruby Hash
that serializes directly to a valid OpenSearch query body.

Caller usage:

```ruby
t = SearchParser::Transformer::OpenSearchQuery.new(
  default_fields: ["title^4", "description", "subject"]
)
parser = SearchParser::Parser.new(fields: %w[title author date])
body   = t.transform(parser.parse("bill title:mike"))
# => { query: { bool: { should: [...], minimum_should_match: 1 } } }
```

The hash returned by `transform(search_node)` is intended as the value of an OpenSearch
request body's `query` key, or as the entire body if the caller wraps it.

---

## Configuration

| Parameter | Type | Purpose |
|---|---|---|
| `default_fields` | `Array<String>` | Fields used for all unfielded nodes (Term, Terms, Phrase). Supports `field^boost` notation. |

No other options at this time. Additional knobs (fuzziness, slop, operator override) are
reserved for future work.

---

## Field Threading

Several AST nodes nest a child value inside a field context — for example,
`Fielded("title", AndNode(Term("bill"), Term("mike")))`.  The child terms must
emit single-field `match` queries against `title`, not `multi_match` against all
default fields.

Field context is threaded via a private `transform_in_field(field, node)` method.
`fielded_transform` calls it instead of `transform`:

```ruby
def fielded_transform(node)
  transform_in_field(node.field, node.value)
end

def transform_in_field(field, node)
  case node
  when AST::Term    then { match:        { field => { query: node.value } } }
  when AST::Terms   then { match:        { field => { query: node.terms.join(" "), operator: "or" } } }
  when AST::Phrase  then { match_phrase: { field => { query: node.value } } }
  when AST::AndNode then { bool: { must: [transform_in_field(field, node.left),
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

This keeps field context explicit in the call signature — no instance variable,
no `ensure` guard, no hidden contract.  Leaf nodes (Term, Terms, Phrase) do not
check any state; they are pure value-bearers.  The `transform_in_field` method
is entirely private to `OpenSearchQuery` and does not affect the base `Transformer`
interface or any other transformer subclass.

---

## Filter Hoisting

`FieldedRange` and `FieldedInequality` produce OpenSearch `range` queries.
Range queries do not contribute to relevance scoring and belong in `bool.filter`,
not `bool.must`.

Rules:

- In an **AndNode** context, range child clauses are separated from scoring
  child clauses.  Scoring children go into `must`; range children go into
  `filter`.
- In an **OrNode / MultiClause** context, range children go into `should`
  alongside scoring children.  Moving a range into `filter` here would change
  semantics from "either of these" to "this is required".
- A **standalone** range at the root (the entire query is a FieldedRange or
  FieldedInequality) wraps itself in `{ bool: { filter: [...] } }`.

Practical detection: `and_transform` inspects each child output hash.  A child
is a range clause if its top-level key is `:range`.  Everything else is a
scoring clause.

---

## Node Mapping

### Search

Wraps the root node.  The result is the full query body.

```
search_transform(node)
  => { query: transform(node.root) }
```

---

### Term (single word)

**Unfielded** (`@current_field` is nil):

```json
{
  "multi_match": {
    "query": "<value>",
    "fields": ["<default_fields>"],
    "type": "best_fields"
  }
}
```

**Fielded** (via `transform_in_field`):

```json
{
  "match": {
    "<field>": { "query": "<value>" }
  }
}
```

---

### Terms (multiple whitespace-separated words, no operator)

Tokens are joined with a space and sent as a single `query` string.  The
`match` / `multi_match` analyzer splits them back into terms.

**Unfielded:**

```json
{
  "multi_match": {
    "query": "<term1> <term2> ...",
    "fields": ["<default_fields>"],
    "type": "best_fields",
    "operator": "or"
  }
}
```

**Fielded** (via `transform_in_field`):

```json
{
  "match": {
    "<field>": { "query": "<term1> <term2> ...", "operator": "or" }
  }
}
```

---

### Phrase (double-quoted string)

**Unfielded:**

```json
{
  "multi_match": {
    "query": "<phrase text>",
    "fields": ["<default_fields>"],
    "type": "phrase"
  }
}
```

**Fielded** (via `transform_in_field`):

```json
{
  "match_phrase": {
    "<field>": { "query": "<phrase text>" }
  }
}
```

---

### Fielded (field:value)

`fielded_transform` delegates entirely to `transform_in_field(node.field, node.value)`.
No wrapper is emitted.  The output shape is determined by the value node's type
(see `transform_in_field` in Field Threading above).

---

### AndNode (explicit AND)

Scoring children → `must`.  Range children → `filter`.

```json
{
  "bool": {
    "must":   [ "<scoring children>" ],
    "filter": [ "<range children>" ]
  }
}
```

If there are no range children, omit `filter`.  If there are no scoring
children (unusual but possible with two range operands), omit `must`.

Example — `bill AND date:[2020 TO 2023]`:

```json
{
  "bool": {
    "must":   [{ "multi_match": { "query": "bill", "fields": ["..."] } }],
    "filter": [{ "range": { "date": { "gte": "2020", "lte": "2023" } } }]
  }
}
```

---

### OrNode (explicit OR)

All children (including any range children) go into `should`.

```json
{
  "bool": {
    "should": [ transform(left), transform(right) ],
    "minimum_should_match": 1
  }
}
```

---

### NotNode (explicit NOT)

```json
{
  "bool": {
    "must_not": [ transform(operand) ]
  }
}
```

A bare `NOT x` has no positive criteria and will match all documents that do
not contain `x`.  In practice it only appears as part of a larger expression
(e.g. `bill AND NOT mike`), which is handled by the enclosing AndNode.

---

### MultiClause (adjacent independent clauses)

All clauses go into `should`.  `minimum_should_match: 1` is always emitted
(at root it is required for correctness; in nested position it is harmless and
keeps semantics consistent).

```json
{
  "bool": {
    "should": [ transform(clause1), transform(clause2), ... ],
    "minimum_should_match": 1
  }
}
```

Example — `bill title:mike`:

```json
{
  "bool": {
    "should": [
      { "multi_match": { "query": "bill", "fields": ["title^4", "description"] } },
      { "match": { "title": { "query": "mike" } } }
    ],
    "minimum_should_match": 1
  }
}
```

---

### FieldedInequality (field:[op value])

Produces a bare `range` clause.  Parent context determines placement (see
Filter Hoisting above).

Operator mapping:

| Parser token | OpenSearch key |
|---|---|
| `<`  | `lt`  |
| `<=` | `lte` |
| `>`  | `gt`  |
| `>=` | `gte` |

```json
{ "range": { "<field>": { "<op>": "<value>" } } }
```

Standalone (root-level):

```json
{ "bool": { "filter": [{ "range": { "<field>": { "<op>": "<value>" } } }] } }
```

---

### FieldedRange (field:[lower TO upper])

Produces a bare `range` clause covering both bounds (inclusive).

```json
{ "range": { "<field>": { "gte": "<lower>", "lte": "<upper>" } } }
```

Standalone (root-level):

```json
{ "bool": { "filter": [{ "range": { "<field>": { "gte": "<lower>", "lte": "<upper>" } } }] } }
```

---

## Complete Examples

### `bill dueber`

AST: `Terms(["bill", "dueber"])`

```json
{
  "query": {
    "multi_match": {
      "query": "bill dueber",
      "fields": ["title^4", "description"],
      "type": "best_fields",
      "operator": "or"
    }
  }
}
```

---

### `bill title:mike`

AST: `MultiClause([Term("bill"), Fielded("title", Term("mike"))])`

```json
{
  "query": {
    "bool": {
      "should": [
        { "multi_match": { "query": "bill", "fields": ["title^4", "description"], "type": "best_fields" } },
        { "match": { "title": { "query": "mike" } } }
      ],
      "minimum_should_match": 1
    }
  }
}
```

---

### `title:(bill AND mike)`

AST: `Fielded("title", AndNode(Term("bill"), Term("mike")))`

```json
{
  "query": {
    "bool": {
      "must": [
        { "match": { "title": { "query": "bill" } } },
        { "match": { "title": { "query": "mike" } } }
      ]
    }
  }
}
```

---

### `"wind rises" AND date:[2020 TO 2023]`

AST: `AndNode(Phrase("wind rises"), FieldedRange("date", Term("2020"), Term("2023")))`

```json
{
  "query": {
    "bool": {
      "must": [
        { "multi_match": { "query": "wind rises", "fields": ["title^4", "description"], "type": "phrase" } }
      ],
      "filter": [
        { "range": { "date": { "gte": "2020", "lte": "2023" } } }
      ]
    }
  }
}
```

---

### `NOT bill`

AST: `NotNode(Term("bill"))`

```json
{
  "query": {
    "bool": {
      "must_not": [
        { "multi_match": { "query": "bill", "fields": ["title^4", "description"], "type": "best_fields" } }
      ]
    }
  }
}
```

---

### `title:(bill AND mike) OR author:dueber`

AST: `OrNode(Fielded("title", AndNode(Term("bill"), Term("mike"))), Fielded("author", Term("dueber")))`

```json
{
  "query": {
    "bool": {
      "should": [
        {
          "bool": {
            "must": [
              { "match": { "title": { "query": "bill" } } },
              { "match": { "title": { "query": "mike" } } }
            ]
          }
        },
        { "match": { "author": { "query": "dueber" } } }
      ],
      "minimum_should_match": 1
    }
  }
}
```

---

## Summary Table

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
| `NotNode` | `bool.must_not` | No positive criteria alone |
| `MultiClause` | `bool.should` msm:1 | Always emits minimum_should_match |
| `FieldedInequality` | `range` with single bound | In filter when AND child; in should when OR/MultiClause child |
| `FieldedRange` | `range` with gte+lte | Same hoisting rules as FieldedInequality |
