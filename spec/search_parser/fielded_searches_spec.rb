# frozen_string_literal: true

require_relative "../search_parser_spec_support"

RSpec.describe SearchParser do
  include_context "SearchParser parser"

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
  end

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

    it "no space after inequality op" do
      ast = parser.parse("title:[>bill]").root
      expect(ast).to be_a(SearchParser::AST::FieldedInequality)
      expect(ast.operator).to eq(">")
      expect(ast.value).to eq(SearchParser::AST::Term.new("bill"))
    end

    it "inequality operator with no value is plain Fielded" do
      ast = parser.parse("title:[<=]").root
      expect(ast).to be_a(SearchParser::AST::Fielded)
      expect(ast.value).to eq(SearchParser::AST::Term.new("<="))
    end

    it "multiple spaces after inequality op are collapsed" do
      ast = parser.parse("title:[>  bill]").root
      expect(ast).to be_a(SearchParser::AST::FieldedInequality)
      expect(ast.operator).to eq(">")
      expect(ast.value).to eq(SearchParser::AST::Term.new("bill"))
    end

    it "phrase inside bracket inequality" do
      ast = parser.parse('title:[> "bill dueber"]').root
      expect(ast).to be_a(SearchParser::AST::FieldedInequality)
      expect(ast.operator).to eq(">")
      expect(ast.value).to eq(SearchParser::AST::Phrase.new("bill dueber"))
    end
  end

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


end
