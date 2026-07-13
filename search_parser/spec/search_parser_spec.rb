# frozen_string_literal: true

require "search_parser"

RSpec.describe SearchParser do
  let(:parser) { described_class::Parser.new(fields: %w[title author date]) }

  # ---------------------------------------------------------------------------
  # Basic terms
  # ---------------------------------------------------------------------------
  describe "terms" do
    it "parses a single word as a Terms node wrapping a Term" do
      ast = parser.parse("bill").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast.terms.size).to eq(1)
      expect(ast.terms.first).to be_a(SearchParser::AST::Term)
      expect(ast.terms.first.value).to eq("bill")
    end

    it "parses two adjacent terms as a Terms node (not implicit AND)" do
      expected = SearchParser::AST::Terms.new([
        SearchParser::AST::Term.new("bill"),
        SearchParser::AST::Term.new("dueber")
      ])
      ast = parser.parse("bill dueber").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast).to eq(expected)
    end

    it "parses three adjacent terms" do
      expected = SearchParser::AST::Terms.new([
        SearchParser::AST::Term.new("a"),
        SearchParser::AST::Term.new("b"),
        SearchParser::AST::Term.new("c")
      ])
      ast = parser.parse("a b c").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast).to eq(expected)
    end

    it "accepts terms with digits" do
      ast = parser.parse("one2three").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast.terms.size).to eq(1)
      expect(ast.terms.first.value).to eq("one2three")
    end

    it "accepts terms with hyphens" do
      ast = parser.parse("hand-wipe").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast.terms.first.value).to eq("hand-wipe")
    end

    it "accepts terms with plus signs" do
      ast = parser.parse("c++").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast.terms.first.value).to eq("c++")
    end

    it "handles leading/trailing whitespace" do
      ast = parser.parse("  bill  ").root
      expect(ast).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("bill")]))
    end

    it "raises on empty input" do
      expect { parser.parse("") }.to raise_error(SearchParser::ExpectedTermError)
    end

    it "raises on only whitespace" do
      expect { parser.parse("   ") }.to raise_error(SearchParser::ExpectedTermError)
    end
  end

  # ---------------------------------------------------------------------------
  # Phrases
  # ---------------------------------------------------------------------------
  describe "phrases" do
    it "parses a double-quoted phrase" do
      ast = parser.parse('"bill dueber"').root
      expect(ast).to be_a(SearchParser::AST::Phrase)
      expect(ast.value).to eq("bill dueber")
    end

    it "phrase breaks up a term run, creating a MultiClause" do
      # mike bill "molly dueber" AND sharon
      # → MultiClause([Terms([Term("mike"), Term("bill")]), AndNode(Phrase("molly dueber"), Terms([Term("sharon")]))])
      ast = parser.parse('mike bill "molly dueber" AND sharon').root
      expect(ast).to be_a(SearchParser::AST::MultiClause)
      expect(ast.clauses.size).to eq(2)

      clause1 = ast.clauses[0]
      expect(clause1).to be_a(SearchParser::AST::Terms)
      expect(clause1.terms.map(&:value)).to eq(%w[mike bill])

      clause2 = ast.clauses[1]
      expect(clause2).to be_a(SearchParser::AST::AndNode)
      expect(clause2.left).to eq(SearchParser::AST::Phrase.new("molly dueber"))
      expect(clause2.right).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("sharon")]))
    end
  end

  # ---------------------------------------------------------------------------
  # Boolean operators
  # ---------------------------------------------------------------------------
  describe "boolean operators" do
    it "parses AND between two expressions" do
      ast = parser.parse("bill AND mike").root
      expect(ast).to be_a(SearchParser::AST::AndNode)
      expect(ast.left).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("bill")]))
      expect(ast.right).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("mike")]))
    end

    it "parses OR between two expressions" do
      ast = parser.parse("bill OR mike").root
      expect(ast).to be_a(SearchParser::AST::OrNode)
      expect(ast.left).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("bill")]))
      expect(ast.right).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("mike")]))
    end

    it "parses NOT" do
      ast = parser.parse("NOT bill").root
      expect(ast).to be_a(SearchParser::AST::NotNode)
      expect(ast.operand).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("bill")]))
    end

    it "respects OR / AND precedence: bill dueber OR mike dueber AND molly" do
      # (bill dueber) OR ((mike dueber) AND (molly))
      ast = parser.parse("bill dueber OR mike dueber AND molly").root
      expect(ast).to be_a(SearchParser::AST::OrNode)

      left = ast.left
      expect(left).to be_a(SearchParser::AST::Terms)
      expect(left).to eq(SearchParser::AST::Terms.new([
        SearchParser::AST::Term.new("bill"),
        SearchParser::AST::Term.new("dueber")
      ]))

      right = ast.right
      expect(right).to be_a(SearchParser::AST::AndNode)
      expect(right.left).to be_a(SearchParser::AST::Terms)
      expect(right.left).to eq(SearchParser::AST::Terms.new([
        SearchParser::AST::Term.new("mike"),
        SearchParser::AST::Term.new("dueber")
      ]))
      expect(right.right).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("molly")]))
    end

    it "respects AND over OR: bill AND mike OR molly → (bill AND mike) OR molly" do
      ast = parser.parse("bill AND mike OR molly").root
      expect(ast).to be_a(SearchParser::AST::OrNode)
      expect(ast.left).to be_a(SearchParser::AST::AndNode)
      expect(ast.right).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("molly")]))
    end

    it "respects NOT precedence: NOT bill AND mike → (NOT bill) AND mike" do
      ast = parser.parse("NOT bill AND mike").root
      expect(ast).to be_a(SearchParser::AST::AndNode)
      expect(ast.left).to be_a(SearchParser::AST::NotNode)
      expect(ast.left.operand).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("bill")]))
      expect(ast.right).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("mike")]))
    end

    it "treats lowercase 'and' as a regular term" do
      ast = parser.parse("bill and mike").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast).to eq(SearchParser::AST::Terms.new([
        SearchParser::AST::Term.new("bill"),
        SearchParser::AST::Term.new("and"),
        SearchParser::AST::Term.new("mike")
      ]))
    end

    it "treats lowercase 'or' as a regular term" do
      ast = parser.parse("bill or mike").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast).to eq(SearchParser::AST::Terms.new([
        SearchParser::AST::Term.new("bill"),
        SearchParser::AST::Term.new("or"),
        SearchParser::AST::Term.new("mike")
      ]))
    end

    it "treats lowercase 'not' as a regular term" do
      ast = parser.parse("not bill").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast).to eq(SearchParser::AST::Terms.new([
        SearchParser::AST::Term.new("not"),
        SearchParser::AST::Term.new("bill")
      ]))
    end

    it "allows mixed-case words that are not operators" do
      ast = parser.parse("Mike AND Bill").root
      expect(ast).to be_a(SearchParser::AST::AndNode)
      expect(ast.left).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("Mike")]))
      expect(ast.right).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("Bill")]))
    end
  end

  # ---------------------------------------------------------------------------
  # Parentheses
  # ---------------------------------------------------------------------------
  describe "parentheses" do
    it "parses parenthesized groups" do
      ast = parser.parse("(bill AND mike)").root
      expect(ast).to be_a(SearchParser::AST::AndNode)
      expect(ast.left).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("bill")]))
      expect(ast.right).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("mike")]))
    end

    it "parens override precedence" do
      ast = parser.parse("bill AND (mike OR molly)").root
      expect(ast).to be_a(SearchParser::AST::AndNode)
      expect(ast.right).to be_a(SearchParser::AST::OrNode)
    end

    it "parses nested parentheses" do
      ast = parser.parse("((bill AND mike) OR molly)").root
      expect(ast).to be_a(SearchParser::AST::OrNode)
      expect(ast.left).to be_a(SearchParser::AST::AndNode)
      expect(ast.right).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("molly")]))
    end

    it "rejects mismatched parentheses" do
      expect { parser.parse("(bill AND mike") }.to raise_error(SearchParser::MissingCloseParenError)
    end
  end

  # ---------------------------------------------------------------------------
  # Multiple clauses (MultiClause)
  # ---------------------------------------------------------------------------
  describe "multi-clause" do
    it "adjacent paren groups form a MultiClause" do
      ast = parser.parse("(bill AND mike) (molly AND sharon)").root
      expect(ast).to be_a(SearchParser::AST::MultiClause)
      expect(ast.clauses.size).to eq(2)
      expect(ast.clauses[0]).to be_a(SearchParser::AST::AndNode)
      expect(ast.clauses[1]).to be_a(SearchParser::AST::AndNode)
    end

    it "single paren group wraps without MultiClause" do
      ast = parser.parse("(bill AND mike)").root
      expect(ast).not_to be_a(SearchParser::AST::MultiClause)
      expect(ast).to be_a(SearchParser::AST::AndNode)
    end

    it "term run followed by paren group forms MultiClause" do
      ast = parser.parse("bill mike (molly AND sharon)").root
      expect(ast).to be_a(SearchParser::AST::MultiClause)
      expect(ast.clauses.size).to eq(2)
      expect(ast.clauses[0]).to be_a(SearchParser::AST::Terms)
      expect(ast.clauses[1]).to be_a(SearchParser::AST::AndNode)
    end

    it "term followed by fielded search forms MultiClause" do
      ast = parser.parse("bill title:mike").root
      expect(ast).to be_a(SearchParser::AST::MultiClause)
      expect(ast.clauses.size).to eq(2)
      expect(ast.clauses[0]).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("bill")]))
      expect(ast.clauses[1]).to be_a(SearchParser::AST::Fielded)
      expect(ast.clauses[1].field).to eq("title")
      expect(ast.clauses[1].value).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("mike")]))
    end

    it "phrase breaks term run into separate clauses" do
      ast = parser.parse('mike bill "molly dueber" AND sharon').root
      expect(ast).to be_a(SearchParser::AST::MultiClause)
      expect(ast.clauses.size).to eq(2)
      expect(ast.clauses[0]).to be_a(SearchParser::AST::Terms)
      expect(ast.clauses[1]).to be_a(SearchParser::AST::AndNode)
    end

    it "nested MultiClause inside parens" do
      ast = parser.parse("((bill AND mike) (molly AND sharon))").root
      expect(ast).to be_a(SearchParser::AST::MultiClause)
      expect(ast.clauses.size).to eq(2)
    end
  end

  # ---------------------------------------------------------------------------
  # Fielded searches
  # ---------------------------------------------------------------------------
  describe "fielded searches" do
    it "field:single_term" do
      ast = parser.parse("title:bill").root
      expect(ast).to be_a(SearchParser::AST::Fielded)
      expect(ast.field).to eq("title")
      expect(ast.value).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("bill")]))
    end

    it "field:term_run binds the run as a Terms node" do
      ast = parser.parse("title:bill mike").root
      # title binds tightly: title:(bill mike)
      expect(ast).to be_a(SearchParser::AST::Fielded)
      expect(ast.field).to eq("title")
      expect(ast.value).to be_a(SearchParser::AST::Terms)
      expect(ast.value).to eq(SearchParser::AST::Terms.new([
        SearchParser::AST::Term.new("bill"),
        SearchParser::AST::Term.new("mike")
      ]))
    end

    it "field:phrase" do
      ast = parser.parse('title:"bill dueber"').root
      expect(ast).to be_a(SearchParser::AST::Fielded)
      expect(ast.value).to eq(SearchParser::AST::Phrase.new("bill dueber"))
    end

    it "field:(grouped expression)" do
      ast = parser.parse("title:(bill AND mike)").root
      expect(ast).to be_a(SearchParser::AST::Fielded)
      expect(ast.value).to be_a(SearchParser::AST::AndNode)
    end

    it "brackets by phrase: title:bill mike AND molly → title:(bill mike) clause-break AND molly" do
      # title:bill mike → Fielded("title", Terms([Term("bill"), Term("mike")]))
      # AND is operator, so this becomes AndNode(Fielded(..., Terms([...])), Terms([Term("molly")]))
      ast = parser.parse("title:bill mike AND molly").root
      expect(ast).to be_a(SearchParser::AST::AndNode)

      left = ast.left
      expect(left).to be_a(SearchParser::AST::Fielded)
      expect(left.field).to eq("title")
      expect(left.value).to be_a(SearchParser::AST::Terms)
      expect(left.value).to eq(SearchParser::AST::Terms.new([
        SearchParser::AST::Term.new("bill"),
        SearchParser::AST::Term.new("mike")
      ]))

      expect(ast.right).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("molly")]))
    end

    it "rejects fielded search inside parens of another fielded" do
      expect { parser.parse("title:(bill OR author:mike)") }.to raise_error(SearchParser::NestedFieldedSearchError)
    end

    it "rejects unknown field when fields are configured" do
      ast = parser.parse("unknown:bill").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast.terms.map(&:value)).to eq(["unknown:bill"])
    end

    it "raises ArgumentError when no fields are provided" do
      expect { described_class::Parser.new(fields: []) }.to raise_error(ArgumentError)
    end

    it "rejects nested field: field:other_field:value" do
      expect { parser.parse("title:author:bill") }.to raise_error(SearchParser::NestedFieldedSearchError)
    end
  end

  # ---------------------------------------------------------------------------
  # Fielded inequality
  # ---------------------------------------------------------------------------
  describe "fielded inequality" do
    it "parses field:[<= value]" do
      ast = parser.parse("title:[<= bill]").root
      expect(ast).to be_a(SearchParser::AST::FieldedInequality)
      expect(ast.field).to eq("title")
      expect(ast.operator).to eq("<=")
      expect(ast.value).to eq(SearchParser::AST::Term.new("bill"))
    end

    it "parses field:[>= value]" do
      ast = parser.parse("title:[>= mike]").root
      expect(ast).to be_a(SearchParser::AST::FieldedInequality)
      expect(ast.operator).to eq(">=")
    end

    it "parses field:[< value]" do
      ast = parser.parse("title:[< 10]").root
      expect(ast).to be_a(SearchParser::AST::FieldedInequality)
      expect(ast.operator).to eq("<")
    end

    it "parses field:[> value]" do
      ast = parser.parse("title:[> 100]").root
      expect(ast).to be_a(SearchParser::AST::FieldedInequality)
      expect(ast.operator).to eq(">")
    end

    it "multiple terms become a phrase" do
      ast = parser.parse("title:[> bill dueber]").root
      expect(ast).to be_a(SearchParser::AST::FieldedInequality)
      expect(ast.value).to eq(SearchParser::AST::Phrase.new("bill dueber"))
    end
  end

  # ---------------------------------------------------------------------------
  # Fielded range
  # ---------------------------------------------------------------------------
  describe "fielded range" do

    it "parses field:[lower TO upper] with uppercase TO" do
      ast = parser.parse("title:[bronte TO dueber]").root
      expect(ast).to be_a(SearchParser::AST::FieldedRange)
      expect(ast.field).to eq("title")
      expect(ast.lower).to eq(SearchParser::AST::Term.new("bronte"))
      expect(ast.upper).to eq(SearchParser::AST::Term.new("dueber"))
    end

    it "inequality prefix produces FieldedInequality slurping the whole value" do
      ast = parser.parse("title:[>= bronte - dueber]").root
      expect(ast).to be_a(SearchParser::AST::FieldedInequality)
      expect(ast.field).to eq("title")
      expect(ast.operator).to eq(">=")
      expect(ast.value).to eq(SearchParser::AST::Phrase.new("bronte - dueber"))
    end

    it "field:[single_term] is treated as a Fielded search" do
      ast = parser.parse("title:[bill]").root
      expect(ast).to be_a(SearchParser::AST::Fielded)
      expect(ast.field).to eq("title")
      expect(ast.value).to eq(SearchParser::AST::Term.new("bill"))
    end

    it "lowercase 'to' inside brackets is a regular term, producing a Fielded" do
      ast = parser.parse("title:[bronte to dueber]").root
      expect(ast).to be_a(SearchParser::AST::Fielded)
      expect(ast.value).to eq(SearchParser::AST::Phrase.new("bronte to dueber"))
    end
  end

  # ---------------------------------------------------------------------------
  # Complex integration
  # ---------------------------------------------------------------------------
  describe "complex queries" do
    it "parses title:(bill AND mike) OR author:dueber" do
      ast = parser.parse("title:(bill AND mike) OR author:dueber").root
      expect(ast).to be_a(SearchParser::AST::OrNode)
      expect(ast.left).to be_a(SearchParser::AST::Fielded)
      expect(ast.left.field).to eq("title")
      expect(ast.left.value).to be_a(SearchParser::AST::AndNode)
      expect(ast.right).to be_a(SearchParser::AST::Fielded)
      expect(ast.right.field).to eq("author")
    end

    it "parses NOT phrase with fielded range" do
      ast = parser.parse('title:(NOT "bill dueber") OR date:[>= 2020]').root
      expect(ast).to be_a(SearchParser::AST::OrNode)

      left = ast.left
      expect(left).to be_a(SearchParser::AST::Fielded)
      expect(left.field).to eq("title")
      expect(left.value).to be_a(SearchParser::AST::NotNode)
      expect(left.value.operand).to eq(SearchParser::AST::Phrase.new("bill dueber"))

      right = ast.right
      expect(right).to be_a(SearchParser::AST::FieldedInequality)
      expect(right.field).to eq("date")
      expect(right.operator).to eq(">=")
    end
  end

  # ---------------------------------------------------------------------------
  # Error handling
  # ---------------------------------------------------------------------------
  describe "error handling" do
    it "treats stray colon as a term" do
      ast = parser.parse(":").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast.terms.map(&:value)).to eq([":"])
    end

    it "treats stray punctuation like @ as a term" do
      ast = parser.parse("bill @ mike").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast.terms.map(&:value)).to eq(["bill", "@", "mike"])
    end

    it "raises on incomplete bracket" do
      expect { parser.parse("title:[> bill") }.to raise_error(SearchParser::MissingCloseBracketError)
    end

    it "raises on extra tokens after valid expression" do
      expect { parser.parse("bill )") }.to raise_error(SearchParser::TrailingContentError)
    end

    it "treats stray bracket as a term when no field prefix" do
      ast = parser.parse("[bill]").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast.terms.map(&:value)).to eq(["[", "bill", "]"])
    end

    it "treats inequality character as a term" do
      ast = parser.parse(">").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast.terms.map(&:value)).to eq([">"])
    end

    it "treats TO outside brackets as a term" do
      ast = parser.parse("TO").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast.terms.map(&:value)).to eq(["TO"])
    end

    it "treats > as a term in expressions" do
      ast = parser.parse("hello > world").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast.terms.map(&:value)).to eq(["hello", ">", "world"])
    end
  end

  # ---------------------------------------------------------------------------
  # Parser creation
  # ---------------------------------------------------------------------------
  describe "Parser creation" do
    it "accepts fields option" do
      p = described_class::Parser.new(fields: %w[title author])
      expect(p.fields).to eq(%w[title author])
    end

    it "freezes the fields list" do
      p = described_class::Parser.new(fields: %w[title])
      expect(p.fields).to be_frozen
    end

    it "raises ArgumentError when fields list is empty" do
      expect { described_class::Parser.new }.to raise_error(ArgumentError)
      expect { described_class::Parser.new(fields: []) }.to raise_error(ArgumentError)
    end
  end

  describe "NestedFieldedSearchError attributes" do
    it "carries outer_field, inner_field, and position" do
      begin
        parser.parse("title:(bill OR author:mike)")
      rescue SearchParser::NestedFieldedSearchError => e
        expect(e.outer_field).to eq("title")
        expect(e.inner_field).to eq("author")
        expect(e.position).to eq(15)
        expect(e.message).to include("title", "author")
      end
    end
  end

  describe "ParseError as catch-all base class" do
    it "still catches all parse errors" do
      expect { parser.parse("(bill AND mike") }.to raise_error(SearchParser::ParseError)
      expect { parser.parse("bill )") }.to raise_error(SearchParser::ParseError)
      expect { parser.parse("title:[> bill") }.to raise_error(SearchParser::ParseError)
      expect { parser.parse("title:(bill OR author:mike)") }.to raise_error(SearchParser::ParseError)
    end
  end
end