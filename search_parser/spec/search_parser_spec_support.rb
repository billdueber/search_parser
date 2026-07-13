# frozen_string_literal: true

require "search_parser"

RSpec.shared_context "SearchParser parser" do
  let(:parser) { SearchParser::Parser.new(fields: %w[title author date]) }
end
