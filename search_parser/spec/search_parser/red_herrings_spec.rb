# frozen_string_literal: true

require_relative "../search_parser_spec_support"

RSpec.describe SearchParser do
  include_context "SearchParser parser"

  describe "brackets and parentheses" do
    it "brackets not attatched to a field is fine" do
      # TODO: parser raises ExpectedTermError on stray brackets; needs parser fix
      ast = parser.parse("hello [world]").root
      expect(ast).to be_a(SearchParser::AST::Terms)
    end

    it "a lone open bracket is fine" do
      # TODO: parser raises ExpectedTermError on stray brackets; needs parser fix
      ast = parser.parse("hello [world").root
      expect(ast).to be_a(SearchParser::AST::Terms)
    end

    it "a lone close bracket is fine" do
      # TODO: parser raises TrailingContentError on stray ']'; needs parser fix
      ast = parser.parse("hello world]").root
      expect(ast).to be_a(SearchParser::AST::Terms)
    end
  end

  describe "fielded red herrings" do

    it "field[hyphenated-word] is treated as simple Fielded search" do
      ast = parser.parse("title:[bill-dueber]").root
      expect(ast).to be_a(SearchParser::AST::Fielded)
      expect(ast.field).to eq("title")
      expect(ast.value).to eq(SearchParser::AST::Term.new("bill-dueber"))
    end

    it "space before the colon is not allowed" do
      # TODO: parser raises ExpectedTermError on lone colon; needs parser fix
      ast = parser.parse("title :bill").root
      expect(ast).to be_a(SearchParser::AST::Terms)
    end

    it "square brackets without a valid field name are ignored" do
      # TODO: parser raises ExpectedTermError on stray brackets; needs parser fix
      ast = parser.parse("hello [bill-dueber] world").root
      expect(ast).to be_a(SearchParser::AST::Terms)
    end

    it "A field name without the trailing colon is ignored" do
      ast = parser.parse("the title is too long").root
      expect(ast).to be_a(SearchParser::AST::Terms)
    end

    it "A non-field name with a colon is ignored" do
      # TODO: parser raises ExpectedTermError on lone colon; needs parser fix
      ast = parser.parse("hello world: you're awesome").root
      expect(ast).to be_a(SearchParser::AST::Terms)
    end

    it "double colon is treated as a term" do
      ast = parser.parse("hello::world").root
      expect(ast).to be_a(SearchParser::AST::Terms)
      expect(ast.terms.map(&:value)).to eq(["hello::world"])
    end
  end
end