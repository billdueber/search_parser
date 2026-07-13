# OpenSearch full-text query cheat sheet

## Quick picks

- `match` - one text field, analyzed search
- `match_phrase` - exact phrase order
- `match_phrase_prefix` - ordered autocomplete with prefix last term
- `match_bool_prefix` - unordered autocomplete with prefix last term
- `multi_match` - same query across many fields
- `combined_fields` - multiple text fields as one field
- `query_string` - full Lucene syntax, strict parsing
- `simple_query_string` - user input, tolerant parsing
- `intervals` - precise order and proximity

## Core semantics

### `match`
- Analyzes the query text then matches terms in one field.
- Default operator is `OR`.
- Use `operator: AND` or `minimum_should_match` to tighten matching.
- Supports `fuzziness`, `prefix_length`, `fuzzy_transpositions`, `max_expansions`, `zero_terms_query`, `lenient`.

### `match_phrase`
- Terms must appear in order.
- `slop` allows limited gaps/reordering.
- `slop: 0` means exact phrase.

### `match_phrase_prefix`
- Same as `match_phrase`, but the last term is a prefix.
- Good for ordered phrase completion.

### `match_bool_prefix`
- All terms except the last are whole-word matches.
- The last term is a prefix.
- Terms can match in any order.

### `multi_match`
- Searches multiple fields with `fields: ["title^4", "body"]`.
- Types:
  - `best_fields` default: best field score wins
  - `most_fields`: scores add up
  - `cross_fields`: terms spread across fields as if one field
  - `phrase`: phrase match per field
  - `phrase_prefix`: phrase-prefix per field
  - `bool_prefix`: bool-prefix per field
- `tie_breaker` controls how much non-best fields contribute.
- `cross_fields` is term-centric and best for split names.
- `fuzziness` is not supported for `cross_fields`, `phrase`, or `phrase_prefix`.
- `slop` only applies to `phrase` and `phrase_prefix`.

### `combined_fields`
- Treats multiple text fields as one unified field.
- Uses BM25F scoring.
- All fields must be `text` and share the same analyzer.
- Best when field lengths differ and you want unified relevance.

### `query_string`
- Full Lucene syntax: boolean operators, fielded search, wildcards, regex, ranges, boosts, proximity.
- Strict syntax: invalid input errors.
- No nested documents.
- Escaping is required for reserved characters; in JSON use `\\`.
- Important params: `default_field`, `default_operator`, `fields`, `allow_leading_wildcard`, `analyze_wildcard`, `quote_field_suffix`, `minimum_should_match`.

### `simple_query_string`
- Same broad idea as `query_string`, but invalid parts are ignored.
- Operators: `+`, `|`, `*`, `"`, `()`, `~n`, `-`.
- Use `flags` to allow or disable operator groups.
- Good for search boxes.

### `intervals`
- For exact proximity and ordering logic.
- Rules: `match`, `prefix`, `wildcard`, `fuzzy`, `all_of`, `any_of`, `filter`.
- `max_gaps` controls distance, `ordered` controls order.
- Prefix, wildcard, and fuzzy expansions are capped at 128 terms.

## Syntax reminders

```text
field:term
"exact phrase"
"phrase"~2
term*
term~2
term^2
[1 TO 10]
{A TO B}
```

Reserved characters in `query_string`:

```text
+ - = && || > < ! ( ) { } [ ] ^ " ~ * ? : \ /
```

## Rule of thumb

- Use `match` for normal search.
- Use `multi_match` or `combined_fields` for multiple fields.
- Use `query_string` only when you need Lucene syntax.
- Use `simple_query_string` for user input.
- Use `intervals` for precision matching.
