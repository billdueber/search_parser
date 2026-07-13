# frozen_string_literal: true

require_relative "../search_parser_spec_support"

RSpec.describe SearchParser do
  include_context "SearchParser parser"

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
end
