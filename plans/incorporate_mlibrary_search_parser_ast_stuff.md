# Incorporate MLibrarySearchParser AST Infrastructure

## Goal

Upgrade the `SearchParser::AST` node classes with the tree-traversal, tree-manipulation, and debugging infrastructure from `MLibrarySearchParser::Node`, while preserving the richer type hierarchy of the current AST.

## Current State (Tree A) — `search_parser/lib/search_parser/ast/`

**12 files, ~160 LoC total.** Minimal base class (`Node` with `to_s` + `==`). Every node is a dead-end data holder — no parent links, no tree walking, no deep copy, no structural manipulation.

| File | Purpose |
|------|---------|
| `node.rb` | `Node` base: `to_s` (abstract), `==`, `eql?` |
| `search.rb` | `Search` — top-level wrapper (raw_input, root) |
| `term.rb` | `Term` — single word leaf |
| `terms.rb` | `Terms` — array of Term/Phrase (word run) |
| `phrase.rb` | `Phrase` — quoted string leaf |
| `and_node.rb` | `AndNode` — binary :and |
| `or_node.rb` | `OrNode` — binary :or |
| `not_node.rb` | `NotNode` — unary :not |
| `multi_clause.rb` | `MultiClause` — n-ary clause list |
| `fielded.rb` | `Fielded` — field:value |
| `fielded_range.rb` | `FieldedRange` — field:[lower TO upper] |
| `fielded_inequality.rb` | `FieldedInequality` — field:[op value] |

## What to Steal (from Tree B) — `mlibrary_search_parser/lib/mlibrary_search_parser/node/`

### P1 — Must Have (traversal foundation)

| Feature | Source | How |
|---------|--------|-----|
| `parent` + `set_parent!` | `BaseNode#set_parent!` | Add to base `Node`. Every binary/unary/fielded/multi constructor calls `set_parent!` on children. Parser must stop re-parenting externally. |
| `children` (abstract on base, implementations on each node) | `BaseNode#children`, overrides in `BinaryNode`, `UnaryNode`, `SearchNode`, `FieldedNode` | Add to base as `[]` (leaf default). Implement on `AndNode`, `OrNode` → `[left, right]`; `NotNode` → `[operand]`; `MultiClause` → `clauses`; `Fielded` → `[value]`; `FieldedRange` → `[lower, upper]`; `FieldedInequality` → `[value]`. |
| `descendants` | `BaseNode#descendants` | Flat list of all children recursively. |
| `flatten` | `BaseNode#flatten` | `descendants.unshift(self)` — all nodes in subtree. |
| `==` using children | `BinaryNode#==`, `UnaryNode#==`, etc. | Current `==` delegates to `to_s` which is fragile. Replace with structural equality (type check + left/right/operand/field equality). |

### P2 — Should Have (tree manipulation)

| Feature | Source | How |
|---------|--------|-----|
| `deep_dup(&blk)` | `BinaryNode#deep_dup`, `UnaryNode#deep_dup`, `SearchNode#deep_dup`, `FieldedNode#deep_dup`, `TokensNode#deep_dup` | Add to every node. Calls `self.class.new(...)` with deep-duped children. Accepts optional block for mutation hook. |
| `select(&blk)` | `BaseNode#select` | `flatten.select { |n| blk.call(n) }` |
| `select_type(type)` | `BaseNode#select_type` | `select { |x| x.is_type?(type) }` |
| `is_type?(type)` | `BaseNode#is_type?` | Compare against a `node_type` symbol. See below. |
| `node_type` (symbol) | `BinaryNode#node_type`, `UnaryNode#node_type`, etc. | Add `node_type` method returning a symbol (:and, :or, :not, :term, :terms, :phrase, :fielded, :fielded_range, :fielded_inequality, :multi_clause, :search). Enables `is_type?(:and)` dispatch. |
| `trim(&blk)` | `BaseNode#trim`, `BinaryNode#trim`, `UnaryNode#trim`, `SearchNode#trim` | Prune subtrees matching the block. Returns `EmptyNode` when root matches. |
| `shake` | `BinaryNode#shake`, `UnaryNode#shake`, `FieldedNode#shake`, `SearchNode#shake`, `TokensNode#shake` | Structural simplification. Most important: field-folding (`title:a AND title:b` → `title:(a AND b)`). Also collapse double-negation. |

### P3 — Nice to Have (display, debugging, error handling)

| Feature | Source | How |
|---------|--------|-----|
| `EmptyNode` | `EmptyNode` | Null-object leaf. `to_s` returns `""`. `node_type` returns `:empty`. `deep_dup` returns self. *Do not* inherit from `TokensNode` — make it a standalone subclass of `Node`. |
| `UnparseableNode` | `UnparseableNode` | Graceful degraded-parse node. `node_type` returns `:unparseable`. `clean_string` downcases text. |
| `clean_string` | `BaseNode#clean_string`, `BinaryNode#clean_string`, `UnaryNode#clean_string`, `SearchNode#clean_string`, `FieldedNode#clean_string`, `UnparseableNode#clean_string` | Minimal-parens output (different from `to_s`). Useful for Solr query construction. |
| `tree_string` | `BinaryNode#tree_string`, `UnaryNode#tree_string`, `SearchNode#tree_string`, `FieldedNode#tree_string`, `TokensNode#tree_string`, `EmptyNode#tree_string` | Depth-indented tree dump for debugging. |
| `inspect` | `BinaryNode#inspect`, `UnaryNode#inspect`, `FieldedNode#inspect`, `TokensNode#inspect`, `EmptyNode#inspect`, `UnparseableNode#inspect` | Compact debug representation. |
| `depth` | `BaseNode#depth` | `parent ? 1 + parent.depth : 0` |
| `root_node?` | `BaseNode#root_node?` | `parent.nil?` |
| `ancestors` | `BaseNode#ancestors` | `parent ? [parent] + parent.ancestors : []` |
| `positives` / `negatives` | `BaseNode#positives`, `BaseNode#negatives` | Split children by NOT status. |
| `contains_fielded?` | `BaseNode#contains_fielded?` | Does subtree contain a fielded node? |
| `in_fielded?` | `BaseNode#in_fielded?` | Are we inside a fielded node? |
| `tokens_string` / `tokens_phrase` / `wanted_tokens_string` | `BaseNode#tokens_string`, `BaseNode#tokens_phrase`, `BaseNode#wanted_tokens_string` | Extract flat text from token leaves. |
| `renumber!` | `BaseNode#renumber!` | Assign unique ints to every node for Solr local-param naming. |
| `query` / `payload` hash | `BaseNode#query` | Arbitrary annotation hash on every node. |

## What to Keep From Tree A

These are the things Tree A does *better* than Tree B:

| Item | Why |
|------|-----|
| `Term` / `Terms` / `Phrase` split | Richer semantics — single word vs word-run vs quoted string distinguished at the type level. Tree B's `TokensNode` conflates all three. |
| `FieldedRange` / `FieldedInequality` as distinct types | Parser encodes *what kind* of bracket expression. Tree B uses generic `FieldedNode` for everything. |
| `Search` with `raw_input + root` | Preserves original query string alongside parse tree. Tree B's `SearchNode` doubles as both top-level and n-ary clause container. |
| `Transformer` visitor pattern | Clean dispatch via `case/when on class`. Tree B uses `is_type?` on symbols which is more fragile. |

## Things to Change

### `==` Implementation

Current: `other.class == self.class && other.to_s == to_s`

Replace with structural equality per node type — compare children directly, not string representations. This is more correct (two diff trees could produce same `to_s`) and enables `shake` equality checks.

### `deep_dup` and the `&blk` Pattern

The mutation hook (`deep_dup { |n| ... }`) is key for transforms like `lucene_escape_node` — apply a transformation to every node during duplication. This is cleaner than post-hoc tree walk.

### `set_parent!` at Parse Time

Currently the parser constructs nodes and leaves them parentless. After this change, every node constructor (or the parser) must call `set_parent!` on children. Option A: constructors call `set_parent!` internally (like Tree B). Option B: parser calls `set_parent!` after construction. Option A is safer (no dangling parentless nodes).

### `EmptyNode` Integration

Parser never creates an `EmptyNode` — it's only returned by `trim` and `shake`. The `Transformer` needs a `when AST::EmptyNode` branch (or `is_type?(:empty)` guard). The `SearchString` transformer should render it as `""`.

### `UnparseableNode` Integration

Parser currently raises on unparseable input. Optionally, a fallback path could create an `UnparseableNode` and wrap it in a `Search` instead of raising. This is a separate change from the AST upgrade.

## Transformer Adaptation

The current `Transformer#transform` dispatches via `case/when` on class:

```ruby
def transform(node)
  case node
  when AST::Search then search_transform(node)
  when AST::MultiClause then multi_clause_transform(node)
  when AST::OrNode then or_transform(node)
  ...
  end
end
```

This is fine and should be kept. It's cleaner than Tree B's `case node.node_type`. The `when` clauses just need to reference the same classes after the rename/restructure.

## Parser Changes

The parser at `search_parser/lib/search_parser/parser.rb` constructs nodes directly:

```ruby
AST::Term.new(value)
AST::Terms.new(terms)
AST::AndNode.new(left, right)
AST::OrNode.new(left, right)
AST::NotNode.new(operand)
AST::Fielded.new(field_name, value)
AST::FieldedRange.new(field_name, lower, upper)
AST::FieldedInequality.new(field_name, op, value)
AST::MultiClause.new(clauses)
AST::Phrase.new(value)
AST::Search.new(raw_input)
```

If constructors start calling `set_parent!` internally, the parser needs zero changes. If constructors stay parentless, the parser must add `child.set_parent!(self)` after each `new(...)`.

## Test Changes

**~130 references** to `AST::*` classes across 7 spec files. Mechanical rename:

| Old | New |
|-----|-----|
| `AST::Term` | — (keep, but module path may change) |
| `AST::Terms` | — (keep) |
| `AST::Phrase` | — (keep) |
| `AST::AndNode` | — (keep) |
| `AST::OrNode` | — (keep) |
| `AST::NotNode` | — (keep) |
| `AST::Fielded` | — (keep) |
| `AST::FieldedRange` | — (keep) |
| `AST::FieldedInequality` | — (keep) |
| `AST::MultiClause` | — (keep) |
| `AST::Search` | — (keep) |

If the module stays `SearchParser::AST`, **no test renames needed**. The module name is not changing — only the internals of each class.

New tests to add:
- `parent` link traversal
- `children` / `descendants` / `flatten`
- `deep_dup` independence (mutating copy doesn't affect original)
- `trim` / `shake` structural simplification
- `EmptyNode` integration
- `==` structural equality (vs string-based)
- `clean_string` output (different from `to_s`)

## Implementation Plan

### Phase 1 — Base Infrastructure (est. ~45 min)

1. Add `parent`, `set_parent!`, `children`, `descendants`, `flatten`, `depth`, `root_node?`, `ancestors` to `Node` base class
2. Add `node_type` as abstract on `Node`, implement on every subclass
3. Add `is_type?` to `Node`
4. Add `select`, `select_type` to `Node`
5. Fix `==` on every node to use structural equality
6. Update `children` to class-specific implementations

### Phase 2 — Tree Manipulation (est. ~45 min)

7. Add `deep_dup(&blk)` to every node
8. Add `trim(&blk)` to `Node` base, `BinaryNode`-like logic in `AndNode`/`OrNode`/`MultiClause`
9. Add `shake` to relevant nodes (field-folding in `AndNode`/`OrNode`/`Fielded`)
10. Add `EmptyNode` class
11. Add `UnparseableNode` class

### Phase 3 — Display & Debugging (est. ~30 min)

12. Add `clean_string` to nodes that need it
13. Add `tree_string` to every node
14. Add `inspect` to every node
15. Add `renumber!` to `Node`
16. Add `positives`/`negatives`/`contains_fielded?`/`in_fielded?`/`tokens_string`/`tokens_phrase`/`wanted_tokens_string` to `Node`

### Phase 4 — Integration (est. ~30 min)

17. Verify parser still works (no changes needed if constructors call `set_parent!`)
18. Update `Transformer` base if needed (likely no changes — `case/when` on class is fine)
19. Run full spec suite, fix failures
20. Add new specs for infrastructure methods

### Phase 5 — Polish (est. ~30 min)

21. `query`/`payload` hash on `Node`
22. Review `Tree B`'s `BinaryNode#trim` logic for edge cases (empty trimming)
23. Test `shake` field-folding with real Solr-like scenarios
24. Verify `deep_dup` + mutation hook for `lucene_escape_node`-style transforms

## Files to Modify

| File | Change |
|------|--------|
| `lib/search_parser/ast/node.rb` | Add ~20 methods (parent, children, select, deep_dup, trim, shake, clean_string, tree_string, inspect, etc.) |
| `lib/search_parser/ast/term.rb` | `node_type`, `children` (empty), `deep_dup`, `==` (structural), `clean_string`, `tree_string`, `inspect` |
| `lib/search_parser/ast/terms.rb` | Same as Term + `children` returns `terms` |
| `lib/search_parser/ast/phrase.rb` | Same as Term |
| `lib/search_parser/ast/and_node.rb` | `node_type`, `children` (left/right), `deep_dup`, `==` (structural), `trim`, `shake`, `clean_string`, `tree_string`, `inspect` |
| `lib/search_parser/ast/or_node.rb` | Same as AndNode |
| `lib/search_parser/ast/not_node.rb` | `node_type`, `children` (operand), `deep_dup`, `==` (structural), `trim`, `shake`, `clean_string`, `tree_string`, `inspect` |
| `lib/search_parser/ast/fielded.rb` | `node_type`, `children` (value), `deep_dup`, `==` (structural), `shake`, `clean_string`, `tree_string`, `inspect` |
| `lib/search_parser/ast/fielded_range.rb` | `node_type`, `children` (lower, upper), `deep_dup`, `==` (structural), `clean_string`, `tree_string`, `inspect` |
| `lib/search_parser/ast/fielded_inequality.rb` | `node_type`, `children` (value), `deep_dup`, `==` (structural), `clean_string`, `tree_string`, `inspect` |
| `lib/search_parser/ast/multi_clause.rb` | `node_type`, `children` (clauses), `deep_dup`, `==` (structural), `trim`, `shake`, `clean_string`, `tree_string`, `inspect` |
| `lib/search_parser/ast/search.rb` | `node_type`, `children` (root), `deep_dup`, `==` (structural), `clean_string`, `tree_string`, `inspect` |
| **NEW** `lib/search_parser/ast/empty.rb` | `EmptyNode` — null object, `to_s` returns `""` |
| **NEW** `lib/search_parser/ast/unparseable.rb` | `UnparseableNode` — degraded parse, `clean_string` downcases |
| `lib/search_parser.rb` | Add `require_relative "search_parser/ast/empty"` and `require_relative "search_parser/ast/unparseable"` |
| `spec/search_parser/*_spec.rb` | Add new specs for infrastructure methods. No renames needed if module stays `SearchParser::AST`. |

## Open Questions

1. **`set_parent!` in constructor or parser?** Constructor-internal (Tree B style) is safer but changes the public API of every node. Parser-call is less invasive. Recommend: **constructor-internal** — safer, and the constructor is the only place where children are assigned.

2. **`EmptyNode` inheritance?** Tree B inherits from `TokensNode`. This is semantically wrong. Recommend: `EmptyNode < Node` with `to_s` returning `""` and `node_type` returning `:empty`.

3. **`UnparseableNode` now or later?** Currently the parser raises on unparseable input. Adding `UnparseableNode` requires a fallback path in the parser (or `rdparser.rb`). Recommend: add the class now but don't change the parser yet — wire it in a separate PR.

4. **`clean_string` or `to_s`?** Tree B has both with different parens policies. Recommend: keep `to_s` as-is (parens around everything) and add `clean_string` (minimal parens) for Tree B compatibility.

5. **`query`/`payload` hash?** Low priority. Add to `Node` base with default `{}` but don't force usage.