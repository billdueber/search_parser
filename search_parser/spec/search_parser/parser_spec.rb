# frozen_string_literal: true

require_relative "../search_parser_spec_support"

RSpec.describe SearchParser::Parser do
  subject(:parser) { described_class.new(fields: %w[title author date]) }

  # ---------------------------------------------------------------------------
  # Tokenizer edge cases
  # ---------------------------------------------------------------------------

  describe "tokenizer" do
    it "produces correct char_pos for FIELD_PREFIX tokens" do
      result = parser.send(:tokenize, "title:bill")
      expect(result.first.pos).to eq(0)
    end

    it "handles multiple FIELD_PREFIX tokens in sequence" do
      ast = parser.parse("title:bill author:mike").root
      expect(ast).to be_a(SearchParser::AST::MultiClause)
      expect(ast.clauses.size).to eq(2)
      expect(ast.clauses[0].field).to eq("title")
      expect(ast.clauses[1].field).to eq("author")
    end

    it "tokenizes standalone [ as a term when not after a field prefix" do
      ast = parser.parse("[ hello").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast.terms.map(&:value)).to eq(["[", "hello"])
    end

    it "tokenizes standalone ] as a term when not after a field prefix" do
      ast = parser.parse("hello ]").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast.terms.map(&:value)).to eq(["hello", "]"])
    end
  end

  # ---------------------------------------------------------------------------
  # Grammar: NOT NOT double negation
  # ---------------------------------------------------------------------------

  describe "NOT NOT negation" do
    it "parses NOT NOT term as NotNode(NotNode(Term))" do
      ast = parser.parse("NOT NOT bill").root
      expect(ast).to be_a(SearchParser::AST::NotNode)
      expect(ast.operand).to be_a(SearchParser::AST::NotNode)
      expect(ast.operand.operand).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("bill")]))
    end

    it "parses NOT NOT NOT term as triple NotNode" do
      ast = parser.parse("NOT NOT NOT bill").root
      expect(ast).to be_a(SearchParser::AST::NotNode)
      expect(ast.operand).to be_a(SearchParser::AST::NotNode)
      expect(ast.operand.operand).to be_a(SearchParser::AST::NotNode)
    end
  end

  # ---------------------------------------------------------------------------
  # Grammar: triple AND/OR chains (exercise while loops)
  # ---------------------------------------------------------------------------

  describe "chained boolean operators" do
    it "parses a AND b AND c as AndNode(AndNode(a, b), c)" do
      ast = parser.parse("a AND b AND c").root
      expect(ast).to be_a(SearchParser::AST::AndNode)
      expect(ast.left).to be_a(SearchParser::AST::AndNode)
      expect(ast.left.left).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("a")]))
      expect(ast.left.right).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("b")]))
      expect(ast.right).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("c")]))
    end

    it "parses a OR b OR c as OrNode(OrNode(a, b), c)" do
      ast = parser.parse("a OR b OR c").root
      expect(ast).to be_a(SearchParser::AST::OrNode)
      expect(ast.left).to be_a(SearchParser::AST::OrNode)
      expect(ast.left.left).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("a")]))
      expect(ast.left.right).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("b")]))
      expect(ast.right).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("c")]))
    end

    it "parses a AND b AND c AND d as deeply nested AndNode" do
      ast = parser.parse("a AND b AND c AND d").root
      expect(ast).to be_a(SearchParser::AST::AndNode)
      # Left should be AndNode(AndNode(a, b), c)
      expect(ast.left).to be_a(SearchParser::AST::AndNode)
      expect(ast.left.left).to be_a(SearchParser::AST::AndNode)
      expect(ast.right).to eq(SearchParser::AST::Terms.new([SearchParser::AST::Term.new("d")]))
    end
  end

  # ---------------------------------------------------------------------------
  # Grammar: empty parentheses
  # ---------------------------------------------------------------------------

  describe "empty parentheses" do
    it "raises ExpectedTermError for empty parens" do
      expect { parser.parse("()") }.to raise_error(SearchParser::ExpectedTermError)
    end

    it "raises ExpectedTermError for whitespace-only parens" do
      expect { parser.parse("(  )") }.to raise_error(SearchParser::ExpectedTermError)
    end
  end

  # ---------------------------------------------------------------------------
  # Grammar: primary catch-all (ExpectedTermError)
  # ---------------------------------------------------------------------------

  describe "ExpectedTermError" do
    it "raises on empty input" do
      expect { parser.parse("") }.to raise_error(SearchParser::ExpectedTermError)
    end

    it "raises on whitespace-only input" do
      expect { parser.parse("   ") }.to raise_error(SearchParser::ExpectedTermError)
    end
  end

  # ---------------------------------------------------------------------------
  # Parser reuse: parse on the same parser instance twice
  # ---------------------------------------------------------------------------

  describe "parser reuse" do
    it "can parse a second expression on the same instance" do
      ast1 = parser.parse("bill AND mike").root
      expect(ast1).to be_a(SearchParser::AST::AndNode)

      ast2 = parser.parse("molly OR sharon").root
      expect(ast2).to be_a(SearchParser::AST::OrNode)
    end
  end

  # ---------------------------------------------------------------------------
  # Private helper: peek_at with offset
  # ---------------------------------------------------------------------------

  describe "peek_at" do
    it "peek_at(1) returns token at offset 1 after parse" do
      parser.parse("bill AND mike")
      # After parse, @pos is at end; reset to test peek_at
      parser.instance_variable_set(:@pos, 0)
      expect(parser.send(:peek_at, 1).type).to eq(:OP)
    end

    it "peek_at works with offset 0" do
      parser.parse("bill AND mike")
      parser.instance_variable_set(:@pos, 0)
      expect(parser.send(:peek_at).type).to eq(:WORD)
    end
  end

  # ---------------------------------------------------------------------------
  # Error helpers: eoi_error_for and wrong_type_error_for (generic fallback)
  # ---------------------------------------------------------------------------

  describe "error helpers" do
    it "eoi_error_for(:WORD) falls back to Error" do
      expect(parser.send(:eoi_error_for, :WORD)).to eq(SearchParser::Error)
    end

    it "eoi_error_for(:RPAREN) returns MissingCloseParenError" do
      expect(parser.send(:eoi_error_for, :RPAREN)).to eq(SearchParser::MissingCloseParenError)
    end

    it "eoi_error_for(:RBRACKET) returns MissingCloseBracketError" do
      expect(parser.send(:eoi_error_for, :RBRACKET)).to eq(SearchParser::MissingCloseBracketError)
    end

    it "wrong_type_error_for(:WORD) falls back to Error" do
      expect(parser.send(:wrong_type_error_for, :WORD)).to eq(SearchParser::Error)
    end

    it "wrong_type_error_for(:RPAREN) returns ExpectedCloseParenError" do
      expect(parser.send(:wrong_type_error_for, :RPAREN)).to eq(SearchParser::ExpectedCloseParenError)
    end

    it "wrong_type_error_for(:RBRACKET) returns ExpectedCloseBracketError" do
      expect(parser.send(:wrong_type_error_for, :RBRACKET)).to eq(SearchParser::ExpectedCloseBracketError)
    end
  end

  # ---------------------------------------------------------------------------
  # label_for coverage
  # ---------------------------------------------------------------------------

  describe "label_for" do
    it "maps all LABELS entries to human-readable strings" do
      labels = SearchParser::Parser::LABELS
      labels.each do |type, expected_label|
        expect(parser.send(:label_for, type)).to eq(expected_label)
      end
    end

    it "falls back to type.to_s for unknown types" do
      expect(parser.send(:label_for, :UNKNOWN)).to eq("UNKNOWN")
    end
  end

  # ---------------------------------------------------------------------------
  # expect with value validation (defensive path)
  # ---------------------------------------------------------------------------

  describe "expect with value validation" do
    it "raises Error when token value does not match" do
      tokens = parser.send(:tokenize, "title:bill")
      parser.instance_variable_set(:@tokens, tokens)
      parser.instance_variable_set(:@pos, 0)
      parser.send(:advance) # consume FIELD_PREFIX "title:"
      expect { parser.send(:expect, :WORD, "mike") }.to raise_error(SearchParser::Error)
    end

    it "passes when token value matches" do
      tokens = parser.send(:tokenize, "title:bill")
      parser.instance_variable_set(:@tokens, tokens)
      parser.instance_variable_set(:@pos, 0)
      parser.send(:advance) # consume FIELD_PREFIX "title:"
      expect(parser.send(:expect, :WORD, "bill")).to eq("bill")
    end
  end

  # ---------------------------------------------------------------------------
  # @tokens and @pos attr_readers
  # ---------------------------------------------------------------------------

  describe "attr_readers" do
    it "exposes @tokens after parse" do
      parser.parse("bill")
      expect(parser.tokens).to be_an(Array)
      expect(parser.tokens.size).to eq(1)
    end

    it "exposes @pos after parse" do
      parser.parse("bill")
      expect(parser.pos).to eq(1)
    end
  end
end