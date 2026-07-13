# frozen_string_literal: true

require "json"
require_relative "../../spec_helper"
require_relative "../../../lib/search_parser/transformer/json_struct"

RSpec.describe SearchParser::Transformer::JSONStruct do
  let(:parser) { SearchParser::Parser.new(fields: %w[title author date]) }
  let(:transformer) { described_class.new }

  def expect_transform(input, expected)
    search = parser.parse(input)
    expect(transformer.transform(search)).to eq(expected)
  end

  describe "#transform" do
    it "renders a single term" do
      expect_transform(
        "bill",
        {
          type: "search",
          raw_input: "bill",
          root: {
            type: "terms",
            terms: [
              { type: "term", value: "bill" },
            ],
          },
          errors: [],
          warnings: [],
        }
      )
    end

    it "renders a nested search tree" do
      expect_transform(
        'title:(NOT "bill dueber") OR author:dueber',
        {
          type: "search",
          raw_input: 'title:(NOT "bill dueber") OR author:dueber',
          root: {
            type: "or_node",
            left: {
              type: "fielded",
              field: "title",
              value: {
                type: "not_node",
                operand: {
                  type: "phrase",
                  value: "bill dueber",
                },
              },
            },
            right: {
              type: "fielded",
              field: "author",
              value: {
                type: "terms",
                terms: [
                  { type: "term", value: "dueber" },
                ],
              },
            },
          },
          errors: [],
          warnings: [],
        }
      )
    end

    it "renders fielded ranges and inequalities" do
      expect_transform(
        'date:[bronte TO dueber] AND title:[>= bill dueber]',
        {
          type: "search",
          raw_input: 'date:[bronte TO dueber] AND title:[>= bill dueber]',
          root: {
            type: "and_node",
            left: {
              type: "fielded_range",
              field: "date",
              lower: {
                type: "term",
                value: "bronte",
              },
              upper: {
                type: "term",
                value: "dueber",
              },
            },
            right: {
              type: "fielded_inequality",
              field: "title",
              operator: ">=",
              value: {
                type: "phrase",
                value: "bill dueber",
              },
            },
          },
          errors: [],
          warnings: [],
        }
      )
    end

    it "renders multi-term runs" do
      expect_transform(
        "bill dueber",
        {
          type: "search",
          raw_input: "bill dueber",
          root: {
            type: "terms",
            terms: [
              { type: "term", value: "bill" },
              { type: "term", value: "dueber" },
            ],
          },
          errors: [],
          warnings: [],
        }
      )
    end
  end

  describe "error handling" do
    it "rejects unsupported nodes" do
      expect { transformer.transform(Object.new) }.to raise_error(ArgumentError, /Unsupported AST node/)
    end
  end
end
