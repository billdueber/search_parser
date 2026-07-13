# Search Query Language -- Cheat Sheet

## What is this?

This page describes the search query language accepted by the
SearchParser library.  If you type a query into a search box powered
by this library, these are the rules it follows.

The language is designed to be **predictable and readable** -- not
mysterious.  When in doubt, use parentheses to make your intent
unambiguous.

---

## 1. The Basics: Search Terms

A **search term** is any group of characters that are not spaces and
don't mean something special to the parser.  Terms are case-sensitive
-- the parser keeps them exactly as you typed them.

```text
bill
1969
c++
hand-wipe
one2three
@
```

You can put multiple search terms right next to each other:

```text
bill dueber
```

This means "find documents that have both 'bill' and 'dueber' in
them."  The exact relationship between the two terms (they must be
near each other, or can be anywhere in the document, etc.) is up to
the search system that receives the parsed query -- the parser just
groups them together.

---

## 2. Exact Phrases

Wrap words in double quotes to search for an exact phrase:

```text
"bill dueber"
```

A phrase can contain spaces and punctuation.  The quote marks tell
the parser "these words must appear in this exact order."

```text
"to be or not to be"
"c++ programming"
```

---

## 3. Boolean Operators

Three operators are available: **AND**, **OR**, and **NOT**.
They must be typed in ALL CAPS.  Lowercase (like `and`, `or`, `not`)
are treated as regular search terms.

### AND

```text
bill AND mike
```

Both "bill" AND "mike" must match.

### OR

```text
bill OR mike
```

Either "bill" OR "mike" (or both) must match.

### NOT

```text
NOT bill
```

The word "bill" must NOT appear.

You can combine them:

```text
bill AND mike OR molly
```

**Important:** AND binds tighter than OR (see section 7 for details).

---

## 4. Parentheses for Grouping

Use parentheses `( ... )` to group parts of your query.  This is the
most reliable way to control which parts combine with which.

```text
bill AND (mike OR molly)
```

This finds "bill" together with either "mike" or "molly".

Without parentheses:

```text
bill AND mike OR molly
```

This means `(bill AND mike) OR molly` -- because AND binds tighter
than OR.

You can nest parentheses:

```text
((bill AND mike) OR molly)
```

---

## 5. Multiple Clauses

You can write several independent search expressions one after
another.  Each one is called a "clause."  The parser treats them as
separate searches that should all be run.

```text
(bill AND mike) (molly AND sharon)
```

This is two separate searches: one for "bill AND mike", another for
"molly AND sharon".

A phrase or parenthesized expression breaks a run of terms into
separate clauses:

```text
mike bill "molly dueber" AND sharon
```

This is parsed as two clauses:

```
Clause 1: mike bill
Clause 2: "molly dueber" AND sharon
```

A single clause (no adjacent clauses) wraps normally without the
multi-clause wrapper.

---

## 6. Fielded Searches

A **field** is a named part of a document, like "title" or "author."
You can search within a specific field by writing the field name,
followed by a colon `:`, followed by what to search for.

The parser only recognizes field names that have been configured
ahead of time.  A word followed by a colon that is NOT a recognized
field name will cause an error.

### Field with a single term

```text
title:bill
```

### Field with a run of terms

The colon binds tightly to the terms that follow it.  The run of
terms becomes a single value:

```text
title:bill mike AND molly
```

This means `title:(bill mike) AND molly` -- the "title" field gets
both "bill" and "mike", and then the whole document must also match
"molly".

### Field with a phrase

```text
title:"bill dueber"
```

### Field with a parenthesized expression

```text
title:(bill AND mike)
```

You can even use NOT inside:

```text
title:(NOT "bill dueber")
```

### Nested fielded searches are NOT allowed

You cannot put a fielded search inside another fielded search:

```text
title:(bill OR author:mike)    <-- ERROR
```

The parser will tell you that you tried to nest a search on "author"
inside a search on "title".

---

## 7. Fielded Ranges

When searching a field, you can use square brackets `[ ... ]` to
specify a range of values.

### Between two values (range)

Use the word `TO` (uppercase) between two values:

```text
title:[bronte TO dueber]
```

Both sides can also be quoted values when needed:

```text
date:["2023-01-01" TO "2024-01-01"]
```

If a value contains hyphens, quote it so the hyphens stay inside the
value.

### Inequality comparisons

You can use `<`, `<=`, `>`, and `>=` inside brackets:

```text
title:[<= bill]
date:[>= 2020]
title:[< 100]
date:[> 2023-01-01]
```

When you use an inequality, the entire rest of the bracket content
becomes the value.  Multiple terms become a phrase:

```text
title:[> bill dueber]
```

This means `title > "bill dueber"` (the phrase "bill dueber" is the
value being compared).

### Single value in brackets

A single value inside brackets with no operator is treated as a
regular fielded search:

```text
title:[bill]
```

This is the same as `title:bill`.

---

## 8. Precedence Rules (What Binds to What)

When the parser makes sense of your query, it follows these rules,
from tightest-binding to loosest:

| Priority | What binds | Example | How it parses |
|---|---|---|---|
| **1** (tightest) | Search terms next to each other | `bill dueber` | A single "Terms" group |
| **2** | `NOT` | `NOT bill AND mike` | `(NOT bill) AND mike` |
| **3** | `AND` | `bill AND mike OR molly` | `(bill AND mike) OR molly` |
| **4** | `OR` | `bill OR mike AND molly` | `bill OR (mike AND molly)` |
| **5** (loosest) | Adjacent clauses / MultiClause | `(bill) (mike)` | Two separate clauses |

### What this means in practice

**Terms bind tighter than operators.**  A run of terms like
`bill dueber` is always one group, no matter what operators come
after:

```text
bill dueber OR mike dueber AND molly
```

is parsed as:

```
(bill dueber) OR ((mike dueber) AND molly)
```

**NOT binds tighter than AND.**  So:

```text
NOT bill AND mike
```

means `(NOT bill) AND mike`, not `NOT (bill AND mike)`.

**AND binds tighter than OR.**  So:

```text
bill AND mike OR molly
```

means `(bill AND mike) OR molly`.

**Parentheses override everything.**  Use them when you're unsure:

```text
NOT (bill AND mike)
bill AND (mike OR molly)
```

---

## 9. Quick Reference Table

| What you type | What it means | Nodes created |
|---|---|---|
| `bill` | A single search term | Term("bill") inside Terms |
| `bill dueber` | Two terms grouped together | Terms([Term("bill"), Term("dueber")]) |
| `"bill dueber"` | Exact phrase | Phrase("bill dueber") |
| `bill AND mike` | Both terms must match | AndNode(left, right) |
| `bill OR mike` | Either term must match | OrNode(left, right) |
| `NOT bill` | Term must not match | NotNode(operand) |
| `(bill OR mike) AND molly` | Grouped expression | AndNode(OrNode(...), ...) |
| `(bill AND mike) (molly AND sharon)` | Two separate searches | MultiClause([clause1, clause2]) |
| `title:bill` | Search in a specific field | Fielded("title", Term("bill")) |
| `title:bill mike` | Fielded with two terms | Fielded("title", Terms([...])) |
| `title:(bill AND mike)` | Fielded with boolean expression | Fielded("title", AndNode(...)) |
| `title:[bronte TO dueber]` | Range search | FieldedRange("title", "bronte", "dueber") |
| `title:[<= bill]` | Inequality comparison | FieldedInequality("title", "<=", Term("bill")) |
| `title:[> bill dueber]` | Inequality with phrase value | FieldedInequality("title", ">", Phrase("bill dueber")) |
| `title:[bill]` | Single value in brackets | Fielded("title", Term("bill")) |

---

## 10. What Can Go Wrong (Errors)

| Error | When it happens |
|---|---|
| **Empty input** | You typed nothing or only spaces |
| **Unclosed parentheses** | You opened a `(` but never closed it with `)` |
| **Unclosed brackets** | You opened a `[` but never closed it with `]` |
| **Extra content** | There's something after the end of a valid expression, like `bill )` |
| **Stray colon** | A colon `:` without a recognized field name before it, like just `:` |
| **Stray brackets** | Square brackets `[` without a field name before them, like `[bill]` |
| **Nested fielded search** | A fielded search inside another fielded search, like `title:(bill OR author:mike)` |
| **Empty brackets** | `field:[]` with nothing inside |
| **Unexpected character** | A character that can't start any valid token (future-proofing) |

---

## 11. Summary of Rules

1. **Terms** are space-free character runs.  Hyphens between words
   (like `hand-wipe`) become part of the term.

2. **Phrases** are double-quoted strings.  They break up runs of
   terms into separate clauses.

3. **AND, OR, NOT** must be ALL CAPS.  Lowercase versions are
   treated as regular search terms.

4. **Parentheses** group expressions and override the default
   precedence.

5. **Fielded searches** use a configured field name followed by a
   colon.  You cannot nest one fielded search inside another.

6. **Bracket ranges** work only inside fielded searches.  Inside
   brackets, use `TO` for ranges and quote hyphenated values.

7. **Precedence** (highest to lowest): Terms bind together >
   NOT > AND > OR > clause separation.

8. **When in doubt, parenthesize.**