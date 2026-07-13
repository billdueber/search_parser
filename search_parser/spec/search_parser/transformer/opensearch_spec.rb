# frozen_string_literal: true

require_relative "../../spec_helper"
require_relative "../../../lib/search_parser/transformer/opensearch"

RSpec.describe SearchParser::Transformer::OpenSearch do
  let(:parser) do
    SearchParser::Parser.new(fields: %w[title author date])
  end

  let(:transformer) do
    described_class.new(default_fields: ["title^4", "description"])
  end

  def t(input)
    transformer.transform(parser.parse(input))
  end

  # ---------------------------------------------------------------------------
  # Unfielded terms
  # ---------------------------------------------------------------------------

  describe "Term (single unfielded word)" do
    it "emits a multi_match best_fields query" do
      expect(t("bill")).to eq(
        {
          query: {
            multi_match: {
              query:  "bill",
              fields: ["title^4", "description"],
              type:   "best_fields",
            },
          },
        }
      )
    end
  end

  describe "Terms (multiple adjacent unfielded words)" do
    it "joins values with spaces and uses operator:or" do
      expect(t("bill dueber")).to eq(
        {
          query: {
            multi_match: {
              query:    "bill dueber",
              fields:   ["title^4", "description"],
              type:     "best_fields",
              operator: "or",
            },
          },
        }
      )
    end
  end

  describe "Phrase (double-quoted string)" do
    it "emits a multi_match phrase query" do
      expect(t('"wind rises"')).to eq(
        {
          query: {
            multi_match: {
              query:  "wind rises",
              fields: ["title^4", "description"],
              type:   "phrase",
            },
          },
        }
      )
    end
  end

  # ---------------------------------------------------------------------------
  # Fielded terms
  # ---------------------------------------------------------------------------

  describe "Fielded term" do
    it "emits a single-field match query" do
      expect(t("title:mike")).to eq(
        { query: { match: { "title" => { query: "mike" } } } }
      )
    end
  end

  describe "Fielded phrase" do
    it "emits a match_phrase query" do
      expect(t('title:"wind rises"')).to eq(
        { query: { match_phrase: { "title" => { query: "wind rises" } } } }
      )
    end
  end

  describe "Fielded terms (adjacent words inside a field)" do
    it "emits a match query with operator:or" do
      # title:bill dueber -> Fielded("title", Terms([bill, dueber]))
      # The whole term run is consumed by the field; no MultiClause is produced.
      expect(t("title:bill dueber")).to eq(
        { query: { match: { "title" => { query: "bill dueber", operator: "or" } } } }
      )
    end
  end

  # ---------------------------------------------------------------------------
  # Boolean operators
  # ---------------------------------------------------------------------------

  describe "AndNode (explicit AND)" do
    it "places scoring children in must" do
      # "bill" and "mike" each parse as single-element Terms — no operator:or
      expect(t("bill AND mike")).to eq(
        {
          query: {
            bool: {
              must: [
                { multi_match: { query: "bill", fields: ["title^4", "description"], type: "best_fields" } },
                { multi_match: { query: "mike", fields: ["title^4", "description"], type: "best_fields" } },
              ],
            },
          },
        }
      )
    end

    it "hoists range children into filter" do
      expect(t('"wind rises" AND date:[2020 TO 2023]')).to eq(
        {
          query: {
            bool: {
              must:   [{ multi_match: { query: "wind rises", fields: ["title^4", "description"], type: "phrase" } }],
              filter: [{ range: { "date" => { gte: "2020", lte: "2023" } } }],
            },
          },
        }
      )
    end

    it "puts both range operands in filter when there are no scoring children" do
      expect(t("date:[2020 TO 2023] AND date:[>= 2021]")).to eq(
        {
          query: {
            bool: {
              filter: [
                { range: { "date" => { gte: "2020", lte: "2023" } } },
                { range: { "date" => { gte: "2021" } } },
              ],
            },
          },
        }
      )
    end
  end

  describe "OrNode (explicit OR)" do
    it "places both children in should with minimum_should_match:1" do
      expect(t("bill OR mike")).to eq(
        {
          query: {
            bool: {
              should: [
                { multi_match: { query: "bill", fields: ["title^4", "description"], type: "best_fields" } },
                { multi_match: { query: "mike", fields: ["title^4", "description"], type: "best_fields" } },
              ],
              minimum_should_match: 1,
            },
          },
        }
      )
    end
  end

  describe "MultiClause (adjacent independent clauses)" do
    it "places all clauses in should with minimum_should_match:1" do
      expect(t("bill title:mike")).to eq(
        {
          query: {
            bool: {
              should: [
                { multi_match: { query: "bill", fields: ["title^4", "description"], type: "best_fields" } },
                { match: { "title" => { query: "mike" } } },
              ],
              minimum_should_match: 1,
            },
          },
        }
      )
    end
  end

  describe "NotNode (explicit NOT)" do
    it "places operand in must_not" do
      expect(t("NOT bill")).to eq(
        {
          query: {
            bool: {
              must_not: [
                { multi_match: { query: "bill", fields: ["title^4", "description"], type: "best_fields" } },
              ],
            },
          },
        }
      )
    end
  end



  # ---------------------------------------------------------------------------
  # Range queries
  # ---------------------------------------------------------------------------

  describe "FieldedRange" do
    it "emits a bare range with gte+lte inside a parent AND's filter" do
      expect(t('"wind rises" AND date:[2020 TO 2023]')).to eq(
        {
          query: {
            bool: {
              must:   [{ multi_match: { query: "wind rises", fields: ["title^4", "description"], type: "phrase" } }],
              filter: [{ range: { "date" => { gte: "2020", lte: "2023" } } }],
            },
          },
        }
      )
    end

    it "wraps a standalone range in bool.filter" do
      expect(t("date:[2020 TO 2023]")).to eq(
        {
          query: {
            bool: {
              filter: [{ range: { "date" => { gte: "2020", lte: "2023" } } }],
            },
          },
        }
      )
    end
  end

  describe "FieldedInequality" do
    it "maps < to lt" do
      expect(t("date:[< 2024]")).to eq(
        { query: { bool: { filter: [{ range: { "date" => { lt: "2024" } } }] } } }
      )
    end

    it "maps <= to lte" do
      expect(t("date:[<= 2024]")).to eq(
        { query: { bool: { filter: [{ range: { "date" => { lte: "2024" } } }] } } }
      )
    end

    it "maps > to gt" do
      expect(t("date:[> 2024]")).to eq(
        { query: { bool: { filter: [{ range: { "date" => { gt: "2024" } } }] } } }
      )
    end

    it "maps >= to gte" do
      expect(t("date:[>= 2024]")).to eq(
        { query: { bool: { filter: [{ range: { "date" => { gte: "2024" } } }] } } }
      )
    end

    it "stays in should when inside an OrNode" do
      # "bill" is single-element Terms — no operator:or on multi_match
      expect(t("bill OR date:[>= 2020]")).to eq(
        {
          query: {
            bool: {
              should: [
                { multi_match: { query: "bill", fields: ["title^4", "description"], type: "best_fields" } },
                { range: { "date" => { gte: "2020" } } },
              ],
              minimum_should_match: 1,
            },
          },
        }
      )
    end
  end

  # ---------------------------------------------------------------------------
  # Fielded boolean sub-expressions (field threading)
  # ---------------------------------------------------------------------------

  describe "Fielded AND" do
    it "emits bool.must with single-field match queries" do
      # title:(bill AND mike) -> Fielded(AndNode(Terms([bill]), Terms([mike])))
      # Each single-element Terms -> match without operator
      expect(t("title:(bill AND mike)")).to eq(
        {
          query: {
            bool: {
              must: [
                { match: { "title" => { query: "bill" } } },
                { match: { "title" => { query: "mike" } } },
              ],
            },
          },
        }
      )
    end
  end

  describe "Fielded OR" do
    it "emits bool.should with single-field match queries" do
      expect(t("title:(bill OR mike)")).to eq(
        {
          query: {
            bool: {
              should: [
                { match: { "title" => { query: "bill" } } },
                { match: { "title" => { query: "mike" } } },
              ],
              minimum_should_match: 1,
            },
          },
        }
      )
    end
  end

  describe "Fielded NOT" do
    it "emits bool.must_not with a single-field match query" do
      expect(t("title:(NOT bill)")).to eq(
        {
          query: {
            bool: {
              must_not: [{ match: { "title" => { query: "bill" } } }],
            },
          },
        }
      )
    end
  end

  # ---------------------------------------------------------------------------
  # Complete plan examples
  # ---------------------------------------------------------------------------

  describe "plan example: title:(bill AND mike) OR author:dueber" do
    it "produces the expected nested bool" do
      expect(t("title:(bill AND mike) OR author:dueber")).to eq(
        {
          query: {
            bool: {
              should: [
                {
                  bool: {
                    must: [
                      { match: { "title"  => { query: "bill" } } },
                      { match: { "title"  => { query: "mike" } } },
                    ],
                  },
                },
                { match: { "author" => { query: "dueber" } } },
              ],
              minimum_should_match: 1,
            },
          },
        }
      )
    end
  end
end
