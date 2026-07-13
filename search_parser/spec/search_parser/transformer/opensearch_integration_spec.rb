# frozen_string_literal: true

require_relative "../../spec_helper"
require "yaml"
require "opensearch"

FIXTURES = YAML.safe_load_file(
  File.expand_path("../../fixtures/opensearch_integration_fixtures.yml", __dir__),
  permitted_classes: [Symbol]
).freeze

RSpec.describe "OpenSearch integration", integration: true do
  # ── server connection ────────────────────────────────────────────────
  let(:opensearch_url) { ENV.fetch("OPENSEARCH_URL", "http://localhost:9200") }
  let(:client) do
    OpenSearch::Client.new(
      url: opensearch_url,
      transport_options: { request: { timeout: 5, open_timeout: 3 } }
    )
  end
  let(:index_name) { "search_parser_integration" }

  # ── parser + transformer ─────────────────────────────────────────────
  let(:parser) { SearchParser::Parser.new(fields: %w[title author date description]) }
  let(:transformer) do
    SearchParser::Transformer::OpenSearch.new(default_fields: ["title^4", "description"])
  end

  # ── server check and document setup, once ────────────────────────────
  before(:all) do
    @client = OpenSearch::Client.new(
      url: ENV.fetch("OPENSEARCH_URL", "http://localhost:9200"),
      transport_options: { request: { timeout: 5, open_timeout: 3 } }
    )
    @index_name = "search_parser_integration"

    # Check server — skip the whole group if unreachable
    begin
      @client.ping
    rescue StandardError
      skip "OpenSearch server unreachable"
    end

    # Create index if missing
    unless @client.indices.exists?(index: @index_name)
      mapping = FIXTURES.fetch("mapping").transform_keys(&:to_s).transform_values { |v|
        v.transform_keys(&:to_s)
      }
      @client.indices.create(
        index: @index_name,
        body: { settings: { number_of_shards: 1, number_of_replicas: 0 },
                mappings: { properties: mapping } }
      )
      @client.cluster.health(wait_for_status: "yellow", timeout: "10s")
    end

    # Fresh re-index
    @client.delete_by_query(
      index: @index_name, body: { query: { match_all: {} } },
      refresh: true, conflicts: "proceed"
    ) rescue nil

    bulk_body = FIXTURES.fetch("documents").flat_map { |doc|
      [
        { index: { _index: @index_name, _id: doc["id"] } },
        doc.reject { |k, _| k == "id" }.transform_keys(&:to_s)
      ]
    }
    @client.bulk(body: bulk_body, refresh: true) unless bulk_body.empty?
  end

  # ── per-test helpers ─────────────────────────────────────────────────
  def run_search(query_string)
    ast = parser.parse(query_string)
    dsl = transformer.transform(ast)
    response = client.search(index: index_name, body: dsl)
    response.dig("hits", "hits").map { |h| h["_id"] }
  rescue SearchParser::ParseError => e
    raise "ParseError for query #{query_string.inspect}: #{e.message}"
  end

  # ── shared examples ──────────────────────────────────────────────────
  RSpec.shared_examples "an integration test case" do |tc|
    it tc.fetch("name") do
      result_ids = run_search(tc.fetch("query"))
      expected_matches = Array(tc.fetch("matches"))
      expected_excludes = Array(tc.fetch("excludes"))

      expect(expected_matches - result_ids).to be_empty,
        "Query #{tc.fetch('query').inspect}: missing matches #{expected_matches - result_ids}"

      intersection = expected_excludes & result_ids
      expect(intersection).to be_empty,
        "Query #{tc.fetch('query').inspect}: unwanted matches #{intersection}"
    end
  end

  # ── generate tests from YAML ─────────────────────────────────────────
  FIXTURES.fetch("test_cases").each do |tc|
    include_examples "an integration test case", tc
  end
end