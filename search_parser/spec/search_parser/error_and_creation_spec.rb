# frozen_string_literal: true

require_relative "../search_parser_spec_support"

RSpec.describe SearchParser do
  include_context "SearchParser parser"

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

    it "rejects fielded search inside parens of another fielded" do
      expect { parser.parse("title:(bill OR author:mike)") }.to raise_error(SearchParser::NestedFieldedSearchError)
    end

    it "raises on empty brackets" do
      expect { parser.parse("title:[]") }.to raise_error(SearchParser::EmptyBracketExpressionError)
    end
  end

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
