# mlibrary_search_parser Node Architecture Critique

**Scope:** `lib/mlibrary_search_parser/node/*`

**Date:** 2026-07-09

---

## Class Hierarchy (as built)

```
BaseNode
├── TokensNode          (leaf — holds raw text string)
│   ├── EmptyNode       (leaf — "nothing" sentinel)
│   └── UnparseableNode (leaf — parse-failure marker)
├── UnaryNode           (one child)
│   └── NotNode
├── BinaryNode          (two children: left, right)
│   ├── AndNode
│   └── OrNode
├── FieldedNode         (one child + field name)
└── SearchNode          (N children: clauses)
```

---

## 1. Liskov Substitution Violations

### `EmptyNode` inherits from `TokensNode`

- Overrides `initialize` to take **zero** arguments, skipping `super`. Any caller expecting a `TokensNode` and passing a string gets an `ArgumentError`.
- `deep_dup` returns `self` (shared reference) instead of a new independent instance — violates the contract established by every other node.
- Conceptually "empty" is a **null-object pattern**, not a kind of token. It should be a direct subclass of `BaseNode` (or use a singleton).

### `UnparseableNode` inherits from `TokensNode`

Slightly more defensible (it holds raw text), but "unparseable" is a parse-state, not a node semantics. Downstream code checking `is_type?(:tokens)` will silently match parse-failures that have no valid structure.

---

## 2. Definite Bug: `EmptyNode` class vs. instance in `BinaryNode#trim`

**File:** `binary.rb`, line 64

```ruby
when [:empty, :empty]
  EmptyNode          # ← returns the Class object, not an instance
```

All other branches return node instances. Returning `Class<EmptyNode>` will fail when any subsequent code calls `.to_s`, `.node_type`, `.is_type?`, etc. on the result. Almost certainly meant to be `EmptyNode.new`.

---

## 3. Undefined Method: `shallowify`

Referenced in:

- `base.rb` line 103 — `children.flat_map(&:shallowify)`
- `binary.rb` line 35 — `[left.shallowify, self, right.shallowify].flatten`

`shallowify` is not defined anywhere in the codebase. It was apparently in a now-deleted file that also contained the parser. Until re-implemented, `descendants` and `flatten` will raise `NoMethodError` on any tree.

---

## 4. `SearchNode#depth` — Fragile Hack

```ruby
def depth
  super - 1
end
```

Attempts to make `SearchNode` transparent for depth calculations. But:

- If `SearchNode` is the root node, `root_node?` returns `true`, `BaseNode#depth` returns `0`, and `super - 1` = `-1`. Negative depth.
- If `SearchNode` is nested inside something, the adjustment is equally brittle.

This is a subtle invariant that future refactors will break.

---

## 5. Missing `trim` on `FieldedNode`

`BaseNode#trim` only checks `self`. `BinaryNode` and `SearchNode` override to recurse. `FieldedNode` does **not** override — so:

```ruby
node = FieldedNode.new("title", NotNode.new(TokensNode.new("foo")))
node.trim_not  # → returns self unchanged
```

The NOT inside the fielded query is never trimmed. Callers who expect `trim_not` to eliminate all NOT subtrees everywhere will get surprising results.

---

## 6. `BaseNode` — Too Much Surface Area

The base class carries:

- **Tree traversal** — `descendants`, `flatten`, `ancestors`, `select`, `select_type`, `children`
- **Presentation** — `to_s`, `clean_string`, `tree_string`, `tree_indent`
- **Query semantics** — `tokens_string`, `tokens_phrase`, `wanted_tokens_string`, `positives`, `negatives`
- **Optimization** — `shake`, `trim`, `trim_not`, `contains_fielded?`, `in_fielded?`
- **Bookkeeping** — `number`, `renumber!`, `query` payload hash

These are **orthogonal concerns**. A visitor pattern or decorator layer for the Solr-specific operations (`tokens_string`, `wanted_tokens_string`, `shake`, `number`/`renumber!`) would keep `BaseNode` lean and make the dataflow explicit.

The open `query` hash ("a hash into which you can stuff whatever you want") is particularly risky — no documented keys, no namespacing, any caller can collide.

---

## 7. `shake` — Domain Logic in the Wrong Layer

`shake` merges same-field siblings (`title:one AND title:two` → `title:(one AND two)`). This is **Solr-specific query normalization**, not a universal AST operation. Embedding it in `BinaryNode`, `FieldedNode`, `TokensNode`, and `SearchNode` couples the tree structure to a particular downstream consumer. A transformer/visitor class would be cleaner and would make the transformation chain testable in isolation.

---

## 8. `SearchNode` — Underspecified Semantics

`SearchNode` holds an array of clauses with no boolean operator between them. The representation is ambiguous:

- `to_s` joins with ` | `
- `clean_string` joins with `" "`

Two callers could interpret the same tree differently. The node should document what the conjunction means, or `SearchNode` should be replaced with a binary tree matching whatever the parser actually produces.

---

## 9. Mutation Safety Gaps

- `parent` is `attr_accessor` — any caller can set `node.parent = something` without the payload initialization in `set_parent!`.
- `BinaryNode` exposes `attr_accessor :left, :right` — setting `node.left = new_child` skips `set_parent!`, breaking the parent-link invariant. No guard or freeze on assignment.
- `renumber!` is manual-only with an acknowledged TODO. After any mutation, numbers go stale silently.

---

## 10. Equality Not Hash-Compatible

`==` is overridden on nodes, but `eql?` and `hash` are not. Using nodes in a `Set` or as `Hash` keys gives identity-based semantics — surprising when structural equality is defined.

---

## 11. `BinaryNode` Treats `:undefined` as a Concrete Operator

`BinaryNode#operator` returns `:undefined` and subclasses override it. But `BinaryNode` is **not** abstract — `BinaryNode.new(left, right)` creates a valid object with `operator == :undefined`. This can produce `UNDEFINED` in `to_s` output silently. Ruby lacks true abstract classes, but a `raise` in the base `operator` method would catch accidental instantiation.

Same pattern in `UnaryNode`.

---

## 12. `EmptyNode` — Broken as TokensNode Subclass

Beyond the LSP violation: `EmptyNode` never sets `@text` (the `initialize` calls `# nothing; just overriding` and never calls `super` or sets the ivar). Any code accessing `.text` on an `EmptyNode` (possible through `select_type(:tokens)` + `.text`) gets `nil` instead of `""`.

---

## 13. Module Declaration Inconsistency

Three files use the flat form; three use the nested block form:

| Style | Files |
|-------|-------|
| `module MLibrarySearchParser::Node` | `base.rb`, `empty.rb`, `search.rb`, `tokens.rb`, `unparseable.rb` |
| `module MLibrarySearchParser; module Node` | `binary.rb`, `fielded.rb`, `unary.rb` |

Works identically, but suggests drift or multiple authors.

---

## Severity Summary

| Severity | Issue |
|----------|-------|
| **Bug** | `EmptyNode` (class) returned instead of `EmptyNode.new` in `BinaryNode#trim` |
| **Bug** | `shallowify` called but undefined |
| **Design** | `EmptyNode` IS-NOT-A `TokensNode` (LSP violation) |
| **Design** | `FieldedNode` missing `trim` override — NOTs inside fields survive |
| **Design** | `SearchNode#depth` hack breaks on root nesting |
| **Design** | `BaseNode` mixes tree traversal, presentation, Solr logic, and mutable bookkeeping |
| **Design** | `shake` embeds Solr normalization in core AST nodes |
| **Design** | `SearchNode` conjunction semantics undocumented and inconsistent |
| **Maintenance** | Open `query` hash with no key contract |
| **Maintenance** | Mutation guards missing on `parent`, `left`, `right` |
| **Correctness** | `eql?`/`hash` missing — `==` alone is misleading for Set/Hash use |
| **Correctness** | `EmptyNode#text` returns `nil` instead of `""` |
| **Minor** | Module declaration style inconsistent |
| **Minor** | `BinaryNode` base class has non-abstract `:undefined` operator |

## Recommendations

1. **Fix the bugs first** — `EmptyNode` vs `EmptyNode.new` on binary.rb line 64, and re-implement `shallowify`.
2. **Make `EmptyNode` a direct subclass of `BaseNode`** — drop the `TokensNode` inheritance; use a singleton or simple leaf.
3. **Extract domain logic** — move `shake`, `renumber!`, `tokens_string`/`wanted_tokens_string`, and the `query` payload hash into visitors or decorators.
4. **Document `SearchNode` semantics** — what conjunction does it represent? Update `to_s`/`clean_string` to agree.
5. **Add mutation guards** — `parent` setter should go through `set_parent!`; `left`/`right` setters too.
6. **Add `eql?`/`hash`** where `==` is defined.
7. **Add `trim` override on `FieldedNode`** to recurse into its query child.