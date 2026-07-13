# frozen_string_literal: true

require_relative "../../spec_helper"
require_relative "../../../lib/search_parser/transformer/search_string"

RSpec.describe SearchParser::Transformer::SearchString do
  let(:parser) { SearchParser::Parser.new(fields: %w[title author date]) }
  let(:transformer) { described_class.new }

  def expect_transform(input, expected)
    search = parser.parse(input)
    rendered = transformer.transform(search)

    expect(rendered).to eq(expected)
    expect(parser.parse(rendered).root).to eq(search.root)
  end

  describe "#transform" do
    it "renders a single term" do
      expect_transform("bill", "bill")
    end

    it "renders adjacent terms as a literal run" do
      expect_transform("bill dueber", "bill dueber")
    end

    it "renders phrases with quotes" do
      expect_transform('"bill dueber"', '"bill dueber"')
    end

    it "renders NOT with explicit parentheses" do
      expect_transform("NOT bill", "(NOT bill)")
    end

    it "renders AND with explicit parentheses" do
      expect_transform("bill AND mike", "(bill AND mike)")
    end

    it "renders OR with explicit parentheses around nested composites" do
      expect_transform("bill AND mike OR molly", "((bill AND mike) OR molly)")
    end

    it "renders multi-clause queries with explicit parentheses" do
      expect_transform(
        "bill mike (molly AND sharon)",
        "(bill mike (molly AND sharon))"
      )
    end

    it "renders fielded single terms" do
      expect_transform("title:bill", "title:(bill)")
    end

    it "renders fielded term runs" do
      expect_transform("title:bill mike", "title:(bill mike)")
    end

    it "renders fielded boolean expressions" do
      expect_transform("title:(bill AND mike)", "title:((bill AND mike))")
    end

    it "renders fielded inequalities" do
      expect_transform("title:[<= bill]", "title:[<= bill]")
    end

    it "renders fielded inequalities with multi-token values as phrases" do
      expect_transform("title:[>= bill dueber]", "title:[>= \"bill dueber\"]")
    end

    it "renders fielded ranges" do
      expect_transform("title:[bronte TO dueber]", "title:[bronte TO dueber]")
    end

    it "renders a deeply nested search string" do
      expect_transform(
        'title:(NOT "bill dueber") OR author:dueber',
        '(title:((NOT "bill dueber")) OR author:(dueber))'
      )
    end
  end

  describe "error handling" do
    it "rejects unsupported nodes" do
      expect { transformer.transform(Object.new) }.to raise_error(ArgumentError, /Unsupported AST node/)
    end
  end
end
