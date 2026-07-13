# frozen_string_literal: true

require_relative "../search_parser_spec_support"

RSpec.describe SearchParser::FieldedParser do
  Token = SearchParser::Parser::Token

  # Build a shallow FieldedParser instance for testing parse_on results.
  # The minimal required setup: fields must be non-empty.
  let(:fields) { %w[title author date] }

  describe ".parse_on" do
    it "parses a fielded phrase (PHRASE branch) and reports consumed tokens" do
      tokens = [
        Token.new(:FIELD_PREFIX, "title:", 0),
        Token.new(:PHRASE, "bill dueber", 6),
      ]
      node, consumed = described_class.parse_on("title", tokens, 1, fields: fields)
      expect(node).to be_a(SearchParser::AST::Fielded)
      expect(node.field).to eq("title")
      expect(node.value).to eq(SearchParser::AST::Phrase.new("bill dueber"))
      expect(consumed).to eq(1)
    end

    it "parses at pos=0 (immediately after field prefix)" do
      tokens = [
        Token.new(:PHRASE, "hello world", 0),
      ]
      node, consumed = described_class.parse_on("title", tokens, 0, fields: fields)
      expect(node).to be_a(SearchParser::AST::Fielded)
      expect(consumed).to eq(1)
    end

    it "parses after skipping tokens (pos > 0)" do
      tokens = [
        Token.new(:WORD, "ignore", 0),
        Token.new(:PHRASE, "real value", 7),
        Token.new(:WORD, "also ignore", 18),
      ]
      node, consumed = described_class.parse_on("title", tokens, 1, fields: fields)
      expect(node).to be_a(SearchParser::AST::Fielded)
      expect(node.value).to eq(SearchParser::AST::Phrase.new("real value"))
      expect(consumed).to eq(1)
    end
  end

  # ---------------------------------------------------------------------------
  # parse_fielded_value case branches
  # ---------------------------------------------------------------------------

  describe "parse_fielded_value dispatch" do
    # LBRACKET branch — see "bracket content" section below for exhaustive tests

    it "handles LPAREN → parenthesised sub-expression" do
      tokens = [
        Token.new(:LPAREN, "(", 0),
        Token.new(:WORD, "bill", 1),
        Token.new(:OP, "AND", 6),
        Token.new(:WORD, "mike", 10),
        Token.new(:RPAREN, ")", 14),
      ]
      node, consumed = described_class.parse_on("title", tokens, 0, fields: fields)
      expect(node).to be_a(SearchParser::AST::Fielded)
      expect(node.field).to eq("title")
      expect(node.value).to be_a(SearchParser::AST::AndNode)
      expect(consumed).to eq(5)
    end

    it "handles PHRASE" do
      tokens = [Token.new(:PHRASE, "hello world", 0)]
      node, consumed = described_class.parse_on("title", tokens, 0, fields: fields)
      expect(node).to be_a(SearchParser::AST::Fielded)
      expect(node.value).to be_a(SearchParser::AST::Phrase)
      expect(node.value.value).to eq("hello world")
    end

    it "handles WORD → term run" do
      tokens = [
        Token.new(:WORD, "bill", 0),
        Token.new(:WORD, "dueber", 5),
        Token.new(:WORD, "mike", 12),
      ]
      node, consumed = described_class.parse_on("title", tokens, 0, fields: fields)
      expect(node).to be_a(SearchParser::AST::Fielded)
      expect(node.value).to be_a(SearchParser::AST::Terms)
      expect(node.value.terms.map(&:value)).to eq(%w[bill dueber mike])
      expect(consumed).to eq(3)
    end

    it "handles FIELD_PREFIX → raises NestedFieldedSearchError" do
      tokens = [Token.new(:FIELD_PREFIX, "author:", 0)]
      expect {
        described_class.parse_on("title", tokens, 0, fields: fields)
      }.to raise_error(SearchParser::NestedFieldedSearchError) { |e|
        expect(e.outer_field).to eq("title")
        expect(e.inner_field).to eq("author")
      }
    end

    it "handles nil (end of input) → raises ExpectedFieldValueError" do
      tokens = []
      expect {
        described_class.parse_on("title", tokens, 0, fields: fields)
      }.to raise_error(SearchParser::ExpectedFieldValueError)
    end

    it "handles unexpected token → raises ExpectedFieldValueError" do
      tokens = [Token.new(:RPAREN, ")", 0)]
      expect {
        described_class.parse_on("title", tokens, 0, fields: fields)
      }.to raise_error(SearchParser::ExpectedFieldValueError)
    end
  end

  # ---------------------------------------------------------------------------
  # Bracket content (LBRACKET branch)
  # ---------------------------------------------------------------------------

  describe "bracket content" do
    it "raises EmptyBracketExpressionError for empty []" do
      tokens = [
        Token.new(:LBRACKET, "[", 0),
        Token.new(:RBRACKET, "]", 1),
      ]
      expect {
        described_class.parse_on("title", tokens, 0, fields: fields)
      }.to raise_error(SearchParser::EmptyBracketExpressionError)
    end

    it "parses [single_word] → Fielded with Term" do
      tokens = [
        Token.new(:LBRACKET, "[", 0),
        Token.new(:WORD, "bill", 1),
        Token.new(:RBRACKET, "]", 5),
      ]
      node, consumed = described_class.parse_on("title", tokens, 0, fields: fields)
      expect(node).to be_a(SearchParser::AST::Fielded)
      expect(node.field).to eq("title")
      expect(node.value).to eq(SearchParser::AST::Term.new("bill"))
      expect(consumed).to eq(3)
    end

    it "parses [multi word] → Fielded with Phrase" do
      tokens = [
        Token.new(:LBRACKET, "[", 0),
        Token.new(:WORD, "bill", 1),
        Token.new(:WORD, "dueber", 6),
        Token.new(:RBRACKET, "]", 12),
      ]
      node, consumed = described_class.parse_on("title", tokens, 0, fields: fields)
      expect(node).to be_a(SearchParser::AST::Fielded)
      expect(node.value).to eq(SearchParser::AST::Phrase.new("bill dueber"))
    end

    it "parses [> single] → FieldedInequality with >" do
      tokens = [
        Token.new(:LBRACKET, "[", 0),
        Token.new(:WORD, ">", 1),
        Token.new(:WORD, "10", 3),
        Token.new(:RBRACKET, "]", 5),
      ]
      node = described_class.parse_on("title", tokens, 0, fields: fields).first
      expect(node).to be_a(SearchParser::AST::FieldedInequality)
      expect(node.operator).to eq(">")
      expect(node.value).to eq(SearchParser::AST::Term.new("10"))
    end

    it "parses [< single] → FieldedInequality with <" do
      tokens = [
        Token.new(:LBRACKET, "[", 0),
        Token.new(:WORD, "<", 1),
        Token.new(:WORD, "100", 3),
        Token.new(:RBRACKET, "]", 6),
      ]
      node = described_class.parse_on("title", tokens, 0, fields: fields).first
      expect(node).to be_a(SearchParser::AST::FieldedInequality)
      expect(node.operator).to eq("<")
      expect(node.value).to eq(SearchParser::AST::Term.new("100"))
    end

    it "parses [>= value] → FieldedInequality with >=" do
      tokens = [
        Token.new(:LBRACKET, "[", 0),
        Token.new(:WORD, ">=", 1),
        Token.new(:WORD, "2020", 4),
        Token.new(:RBRACKET, "]", 8),
      ]
      node = described_class.parse_on("title", tokens, 0, fields: fields).first
      expect(node).to be_a(SearchParser::AST::FieldedInequality)
      expect(node.operator).to eq(">=")
      expect(node.value).to eq(SearchParser::AST::Term.new("2020"))
    end

    it "parses [<= value] → FieldedInequality with <=" do
      tokens = [
        Token.new(:LBRACKET, "[", 0),
        Token.new(:WORD, "<=", 1),
        Token.new(:WORD, "2020", 4),
        Token.new(:RBRACKET, "]", 8),
      ]
      node = described_class.parse_on("title", tokens, 0, fields: fields).first
      expect(node).to be_a(SearchParser::AST::FieldedInequality)
      expect(node.operator).to eq("<=")
      expect(node.value).to eq(SearchParser::AST::Term.new("2020"))
    end

    it "parses [value TO value] → FieldedRange" do
      tokens = [
        Token.new(:LBRACKET, "[", 0),
        Token.new(:WORD, "bronte", 1),
        Token.new(:WORD, "TO", 8),
        Token.new(:WORD, "dueber", 11),
        Token.new(:RBRACKET, "]", 17),
      ]
      node = described_class.parse_on("title", tokens, 0, fields: fields).first
      expect(node).to be_a(SearchParser::AST::FieldedRange)
      expect(node.lower).to eq(SearchParser::AST::Term.new("bronte"))
      expect(node.upper).to eq(SearchParser::AST::Term.new("dueber"))
    end

    it "parses [multi word TO multi word] → FieldedRange with Phrase bounds" do
      tokens = [
        Token.new(:LBRACKET, "[", 0),
        Token.new(:WORD, "early", 1),
        Token.new(:WORD, "bronte", 7),
        Token.new(:WORD, "TO", 14),
        Token.new(:WORD, "late", 17),
        Token.new(:WORD, "dueber", 22),
        Token.new(:RBRACKET, "]", 28),
      ]
      node = described_class.parse_on("title", tokens, 0, fields: fields).first
      expect(node).to be_a(SearchParser::AST::FieldedRange)
      expect(node.lower).to eq(SearchParser::AST::Phrase.new("early bronte"))
      expect(node.upper).to eq(SearchParser::AST::Phrase.new("late dueber"))
    end

    it "treats [<=] (op without value) as plain Fielded with Term" do
      tokens = [
        Token.new(:LBRACKET, "[", 0),
        Token.new(:WORD, "<=", 1),
        Token.new(:RBRACKET, "]", 3),
      ]
      node = described_class.parse_on("title", tokens, 0, fields: fields).first
      # "<=" is not followed by non-empty value, so it's a plain Fielded
      expect(node).to be_a(SearchParser::AST::Fielded)
      expect(node.value).to eq(SearchParser::AST::Term.new("<="))
    end

    it "treats lowercase 'to' inside brackets as plain Fielded" do
      tokens = [
        Token.new(:LBRACKET, "[", 0),
        Token.new(:WORD, "bronte", 1),
        Token.new(:WORD, "to", 8),
        Token.new(:WORD, "dueber", 11),
        Token.new(:RBRACKET, "]", 17),
      ]
      node = described_class.parse_on("title", tokens, 0, fields: fields).first
      # 'to' is lowercase, so no range — produces Fielded with Phrase
      expect(node).to be_a(SearchParser::AST::Fielded)
      expect(node.value).to eq(SearchParser::AST::Phrase.new("bronte to dueber"))
    end

    it "wraps bracket content with phrase when underscores connect words" do
      tokens = [
        Token.new(:LBRACKET, "[", 0),
        Token.new(:WORD, "bill_dueber", 1),
        Token.new(:RBRACKET, "]", 12),
      ]
      node = described_class.parse_on("title", tokens, 0, fields: fields).first
      expect(node).to be_a(SearchParser::AST::Fielded)
      expect(node.value).to eq(SearchParser::AST::Term.new("bill_dueber"))
    end

    it "parses [> phrase with spaces] → FieldedInequality with Phrase" do
      tokens = [
        Token.new(:LBRACKET, "[", 0),
        Token.new(:WORD, ">", 1),
        Token.new(:WORD, "bill", 3),
        Token.new(:WORD, "dueber", 8),
        Token.new(:RBRACKET, "]", 14),
      ]
      node = described_class.parse_on("title", tokens, 0, fields: fields).first
      expect(node).to be_a(SearchParser::AST::FieldedInequality)
      expect(node.operator).to eq(">")
      expect(node.value).to eq(SearchParser::AST::Phrase.new("bill dueber"))
    end

    it "parses [>= phrase TO phrase] → FieldedInequality (inequality beats range)" do
      tokens = [
        Token.new(:LBRACKET, "[", 0),
        Token.new(:WORD, ">=", 1),
        Token.new(:WORD, "bronte", 4),
        Token.new(:WORD, "TO", 11),
        Token.new(:WORD, "dueber", 14),
        Token.new(:RBRACKET, "]", 20),
      ]
      node = described_class.parse_on("title", tokens, 0, fields: fields).first
      expect(node).to be_a(SearchParser::AST::FieldedInequality)
      expect(node.operator).to eq(">=")
      expect(node.value).to eq(SearchParser::AST::Phrase.new("bronte TO dueber"))
    end
  end

  # ---------------------------------------------------------------------------
  # parse_primary override: nested field inside parens of fielded
  # ---------------------------------------------------------------------------

  describe "parse_primary override" do
    it "raises NestedFieldedSearchError for nested field inside parens" do
      tokens = [
        Token.new(:LPAREN, "(", 0),
        Token.new(:FIELD_PREFIX, "author:", 1),
        Token.new(:WORD, "bill", 8),
        Token.new(:RPAREN, ")", 12),
      ]
      # parse_on at pos 0 (the LPAREN) → parse_fielded_value → LPAREN branch →
      # parse_multi_clause → parse_primary sees FIELD_PREFIX
      expect {
        described_class.parse_on("title", tokens, 0, fields: fields)
      }.to raise_error(SearchParser::NestedFieldedSearchError) { |e|
        expect(e.outer_field).to eq("title")
        expect(e.inner_field).to eq("author")
      }
    end
  end

  # ---------------------------------------------------------------------------
  # parse_term_run override: only WORD tokens
  # ---------------------------------------------------------------------------

  describe "parse_term_run override" do
    it "consumes only WORD tokens, one or more" do
      tokens = [
        Token.new(:WORD, "bill", 0),
        Token.new(:WORD, "dueber", 5),
        Token.new(:RPAREN, ")", 11), # non-WORD stop
      ]
      node = described_class.parse_on("title", tokens, 0, fields: fields).first
      expect(node).to be_a(SearchParser::AST::Fielded)
      expect(node.value).to be_a(SearchParser::AST::Terms)
      expect(node.value.terms.map(&:value)).to eq(%w[bill dueber])
    end

    it "stops at the first non-WORD token" do
      tokens = [
        Token.new(:WORD, "bill", 0),
        Token.new(:LBRACKET, "[", 5), # not WORD, so per Parser#parse_term_run this is fine
        Token.new(:WORD, "dueber", 6),
      ]
      node, consumed = described_class.parse_on("title", tokens, 0, fields: fields)
      # FieldedParser#parse_term_run only accepts WORD; LBRACKET stops it.
      # LBRACKET would be consumed by Parser#parse_term_run, but here in
      # FieldedParser it stops before LBRACKET.
      expect(node).to be_a(SearchParser::AST::Fielded)
      expect(node.value).to be_a(SearchParser::AST::Terms)
      expect(node.value.terms.map(&:value)).to eq(["bill"])
      expect(consumed).to eq(1)
    end
  end

  # ---------------------------------------------------------------------------
  # @current_field_name attribute reader
  # ---------------------------------------------------------------------------

  describe "attribute reader" do
    it "current_field_name is exposed" do
      tokens = [Token.new(:PHRASE, "hello", 0)]
      node = described_class.parse_on("title", tokens, 0, fields: fields).first
      expect(node).to be_a(SearchParser::AST::Fielded)
      expect(node.field).to eq("title")
    end
  end
end