# OpenSearch full-text query cheat sheet

Rule of thumb:

- Use `match` family for natural-language search.
- Use `multi_match` or `combined_fields` for multiple fields.
- Use `query_string` only when you want Lucene syntax.
- Use `simple_query_string` for user-entered search text.
- Use `intervals` for precise order/proximity logic.

## 1) Query choice at a glance

| Query | Best for | Core semantics | Key caveats |
|---|---|---|---|
| `match` | One text field | Analyzes input, then matches terms | Default term logic is `OR`; exact-value fields are better handled with filters |
| `match_phrase` | Exact phrases | Terms must appear in order | `slop` allows reordering/gaps |
| `match_phrase_prefix` | Phrase autocomplete | Like `match_phrase`, but last term is a prefix | Prefix only applies to last term |
| `match_bool_prefix` | Search-as-you-type | All but last term are whole-word matches; last term is a prefix | Terms can match in any order |
| `multi_match` | Same query across many fields | Runs one of several match-like strategies | Score behavior depends on `type` |
| `combined_fields` | Multiple text fields treated as one | Unified BM25F scoring across fields | All fields must be `text` and use the same analyzer |
| `query_string` | Power users / explicit syntax | Full Lucene query syntax | Strict syntax; invalid input errors; no nested docs |
| `simple_query_string` | Safe user input | Lucene-like subset with tolerant parsing | Invalid syntax is ignored, not rejected |
| `intervals` | Positional/proximity constraints | Matches by order, gaps, and nested rules | More complex, but very precise |

## 2) Shared syntax patterns

These patterns show up across the full-text query family:

```text
term
"exact phrase"
"phrase with slop"~2
field:term
field:(a OR b)
term*
term~2
[1 TO 10]
{A TO B}
term^2
```

Escaping:

- Reserved characters must be escaped with `\`
- In JSON, use `\\`

Common reserved characters in `query_string`:

```text
+ - = && || > < ! ( ) { } [ ] ^ " ~ * ? : \ /
```

For `simple_query_string`, the main operators are:

```text
+   AND
|   OR
*   prefix at end of term
"   phrase
( ) precedence
~n  fuzziness or slop
-   negation
```

## 3) `match`

Use when you want standard full-text search on one field.

### Semantics
- On `text` fields, OpenSearch analyzes the query string and matches terms.
- On exact-value fields, it matches the exact value.
- Default operator is `OR`.

### Important params
- `query`
- `operator`: `OR` or `AND`
- `minimum_should_match`
- `analyzer`
- `fuzziness`: `AUTO` is usually best
- `prefix_length`
- `fuzzy_transpositions`
- `fuzzy_rewrite`
- `max_expansions`
- `zero_terms_query`: `none` or `all`
- `lenient`

### Typical usage

```json
{
  "query": {
    "match": {
      "title": {
        "query": "wind rise",
        "operator": "and"
      }
    }
  }
}
```

### Notes
- `minimum_should_match` can act like a softer version of `AND`.
- `fuzziness: "AUTO"` roughly means:
  - 0-2 chars: exact
  - 3-5 chars: 1 edit
  - 6+ chars: 2 edits
- If the analyzer removes all tokens, `zero_terms_query` decides whether to match none or all.

## 4) `match_phrase`

Use when word order matters.

### Semantics
- Matches a phrase in order.
- `slop` allows gaps and limited reordering.

### Important params
- `query`
- `analyzer`
- `slop`
- `zero_terms_query`

### Typical usage

```json
{
  "query": {
    "match_phrase": {
      "title": {
        "query": "wind rises",
        "slop": 2
      }
    }
  }
}
```

### Notes
- `slop = 0` means exact phrase.
- `slop >= 2` is needed to allow simple transpositions.

## 5) `match_phrase_prefix`

Use for ordered phrase autocomplete.

### Semantics
- Like `match_phrase`
- The last term is treated as a prefix

### Important params
- `query`
- `analyzer`
- `slop`
- `max_expansions`

### Typical usage

```json
{
  "query": {
    "match_phrase_prefix": {
      "title": {
        "query": "wind ri"
      }
    }
  }
}
```

### Notes
- Good for "wind ri..." style completion.
- `fuzziness` is not supported in phrase-prefix style queries.

## 6) `match_bool_prefix`

Use for search-as-you-type where order is not strict.

### Semantics
- Every term except the last is a whole-word match.
- The last term is a prefix.
- Terms can match in any order.

### Important params
- `query`
- `analyzer`
- `fuzziness`
- `fuzzy_rewrite`
- `fuzzy_transpositions`
- `max_expansions`
- `minimum_should_match`
- `operator`
- `prefix_length`

### Typical usage

```json
{
  "query": {
    "match_bool_prefix": {
      "title": "rises wi"
    }
  }
}
```

### Notes
- Think "boolean autocomplete", not phrase autocomplete.
- Fuzzy settings apply only to the non-final term subqueries.

## 7) `multi_match`

Use when searching the same input across multiple fields.

### Field syntax
- Boost fields with `^`
- Wildcards are allowed in field names

Examples:

```json
"fields": ["title^4", "description"]
"fields": ["speaker", "play_*"]
```

### Types
- `best_fields` default: best matching field wins
- `most_fields`: scores from fields are combined
- `cross_fields`: treats same-analyzer fields as one field
- `phrase`: runs `match_phrase` on each field
- `phrase_prefix`: runs `match_phrase_prefix` on each field
- `bool_prefix`: runs `match_bool_prefix` on each field

### Scoring
- `tie_breaker` controls how much non-best fields contribute
- `best_fields`, `cross_fields`, `phrase`, `phrase_prefix` default to `tie_breaker = 0`
- `most_fields`, `bool_prefix` default to `tie_breaker = 1`

### Important caveats
- `best_fields` and `most_fields` apply `operator` and `minimum_should_match` per field, which is often not what you want for names.
- `cross_fields` is term-centric and better for things like first name + last name.
- `cross_fields` only works well when fields share the same analyzer.
- `fuzziness` is not supported for `cross_fields`, `phrase`, or `phrase_prefix`.
- `slop` is only supported for `phrase` and `phrase_prefix`.

### Rule of thumb
- Use `cross_fields` for person names and other short split fields.
- Use `combined_fields` if you want unified scoring across multiple text fields.

## 8) `combined_fields`

Use when multiple `text` fields should behave like one unified field.

### Semantics
- Treats multiple text fields as one field.
- Uses BM25F scoring.
- Better unified relevance than `cross_fields` when field lengths differ.

### Constraints
- All fields must be `text`
- All fields must use the same analyzer

### Important params
- `query`
- `fields`
- `operator`
- `minimum_should_match`
- `boost`
- `_name`

### Typical usage

```json
{
  "query": {
    "combined_fields": {
      "query": "database systems",
      "fields": ["title^4", "description"]
    }
  }
}
```

### Good fit
- Short title + long body
- First name + last name
- Any case where you want global term matching and consistent scoring

## 9) `query_string`

Use when you want full Lucene syntax and are okay with strict parsing.

### What it supports
- Boolean operators: `AND`, `OR`, `NOT`, `+`, `-`
- Fielded search: `title:wind`
- Phrases: `"wind rises"`
- Proximity: `"wind rises"~4`
- Ranges: `[1 TO 10]`, `{A TO B}`
- Wildcards: `?`, `*`
- Regex: `/w[a-z]nd/`
- Boosting: `term^2`
- Multiple fields via `fields`
- Multiple-field strategy via `type`

### Important params
- `query`
- `fields`
- `type`
- `default_field`
- `default_operator`
- `allow_leading_wildcard`
- `analyze_wildcard`
- `analyzer`
- `quote_analyzer`
- `quote_field_suffix`
- `fuzziness`
- `fuzzy_max_expansions`
- `fuzzy_transpositions`
- `minimum_should_match`
- `phrase_slop`
- `max_determinized_states`
- `rewrite`
- `time_zone`
- `lenient`

### Critical gotchas
- Syntax is strict. Invalid syntax returns an error.
- Nested documents are not returned by `query_string`.
- Leading wildcards are expensive. `allow_leading_wildcard` controls this.
- `analyze_wildcard = true` analyzes trailing `*` queries like `hist*`.
- Pure `*` queries are rewritten as `exists`.
- `>` and `<` are treated as range operators and cannot be escaped.
- If you search many fields with many terms, you can hit `indices.query.bool.max_clause_count`.

### Multiple fields
- `fields` rewrites terms across fields
- `type` can be `best_fields`, `bool_prefix`, `most_fields`, `cross_fields`, `phrase`, or `phrase_prefix`

## 10) `simple_query_string`

Use this for search boxes and user input.

### Semantics
- Like `query_string`, but less strict.
- Invalid syntax is discarded instead of causing an error.

### Operators
- `+` AND
- `|` OR
- `*` prefix
- `"` phrase
- `()` precedence
- `~n` fuzziness or slop
- `-` negation

### Important params
- `query`
- `fields`
- `default_operator`
- `flags`
- `analyze_wildcard`
- `analyzer`
- `auto_generate_synonyms_phrase_query`
- `minimum_should_match`
- `fuzzy_max_expansions`
- `fuzzy_transpositions`
- `fuzzy_prefix_length`
- `lenient`
- `quote_field_suffix`

### Useful flags
- `ALL`
- `AND`
- `OR`
- `NOT`
- `PREFIX`
- `PHRASE`
- `PRECEDENCE`
- `FUZZY`
- `SLOP`
- `ESCAPE`
- `WHITESPACE`
- `NONE`

### Notes
- Default operator is `OR`.
- If you need strict syntax and explicit errors, use `query_string` instead.
- Great for user-facing search because malformed fragments are ignored.

## 11) `intervals`

Use when you need exact positional control.

### Semantics
- Matches by proximity, order, and nested interval rules.
- Produces minimal intervals spanning the matched text.

### Rules
- `match`: analyzed text
- `prefix`: prefix match
- `wildcard`: wildcard pattern
- `fuzzy`: fuzzy term match
- `all_of`: AND
- `any_of`: OR
- `filter`: refine matches

### Key params
- `match`: `query`, `analyzer`, `filter`, `max_gaps`, `ordered`, `use_field`
- `prefix`: `prefix`, `analyzer`, `use_field`
- `wildcard`: `pattern`, `analyzer`, `use_field`
- `fuzzy`: `term`, `analyzer`, `fuzziness`, `transpositions`, `prefix_length`, `use_field`
- `all_of`: `intervals`, `filter`, `max_gaps`, `ordered`
- `any_of`: `intervals`, `filter`
- `filter`: `before`, `after`, `containing`, `contained_by`, `not_*`, `overlapping`, `not_overlapping`, `script`

### Important limits
- `prefix`, `wildcard`, and `fuzzy` rules expand to at most 128 terms
- Starting wildcard patterns with `*` or `?` hurts performance

### Good fit
- "term A near term B"
- "phrase A followed by phrase B"
- "match this, but not if another phrase lies between them"

## 12) Fast selection guide

- Natural language, one field -> `match`
- Exact phrase -> `match_phrase`
- Prefix autocomplete, ordered -> `match_phrase_prefix`
- Prefix autocomplete, unordered -> `match_bool_prefix`
- Multiple fields, normal relevance -> `multi_match`
- Multiple fields, one logical field -> `combined_fields`
- Lucene power syntax -> `query_string`
- User search box -> `simple_query_string`
- Precise proximity/order rules -> `intervals`
