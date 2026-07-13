# Query-language parser

We're building a recursive-descent parser for a query language.
It uses uppercase words for AND/OR/NOT with the normal precedence
rules, and parentheses for grouping and double-quotes for phrases.

Unusual rules include:

- An expression (whether the top-level or within parentheses) can have
  multiple independent clauses. `(bill AND mike) (molly AND sharon)` is a
  legal
  search expresseion -- a multiclause with two clauses.
- There are no implicit AND or ORs -- parallel search trees are possible
  and even likely and
  are represented as a multiclause search.
- AND/OR/NOT only valid if uppercase
- search terms can be essentially any space-free run of characters that
  don't represent
  another operator or clause as stated in this document. `bill`, `1969`,
  `c++`, `hand-wipe`, and `one2three` are all legal terms.
- keep all punctuation that doesn't indicate something about the search (
  parens,
  colon when preceded by a field name, etc.). Leave them part of the
  terms --
  they'll get cleaned up later.
- search terms bind tightly to each other.
  `bill dueber OR mike dueber AND molly` would be parsed as
  `(bill dueber) OR ((mike dueber) AND (molly))`
- a run of search terms is a single entity called TERMS which has
  one or more individual terms in an array. A run of terms
  does not create a multiclause.
- Like operators and parentheses, phrases break up runs of terms, so
  `mike bill "molly dueber" AND sharon` parses as
  `(mike bill) ("molly dueber" AND sharon)`
- A "fielded" search includes the name of a specific field (configurable
  at parser-creation time) followed by an expression, e.g.
  `title:(bill AND mike)`
  The colon binding has lower precendence than search term grouping, so
  `title:bill mike AND molly` is `title:(bill mike) AND molly`
- A fielded search cannot appear in another fielded search.
  `title: author: bill`
  is illegal, as is `title:(bill OR author:mike)`
- a fielded inequality uses  `<`, `<=`, `>` and `>=` are comparison
  operators when in square brackets
  after a field name specifier. `title:[<= bill]` is legal.
- Multiple terms in a fielded range get phrase status.
  `title:[> bill dueber]` parses as `title:[> "bill dueber"]`
- The uppercase word "TO", in a fielded inequality turns it into a "fielded
  range". `title:[bronte TO dueber]`
  would produce a pseudo-code parse tree of
  `{range: { field: "title", lower: "bronte", upper: "dueber}}`
- Punctuation in a context where it doesn't matter should be treated as 
just another character. Square brackets only matter after a `<field>:`
construct. The word `TO` is only important withing those brackets. 
A colon is only interesting if it's right after a valid `<field>`. 


  


  