# frozen_string_literal: true

require_relative "../search_parser_spec_support"

RSpec.describe SearchParser do
  include_context "SearchParser parser"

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
end
