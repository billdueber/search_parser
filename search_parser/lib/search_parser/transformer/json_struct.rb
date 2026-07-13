# frozen_string_literal: true

require "json"
require_relative "../../search_parser"
require_relative "../transformer"

module SearchParser
  class Transformer
    class JSONStruct < Transformer


      private

      def search_transform(node)
        {
          type: "search",
          raw_input: node.raw_input,
          root: transform(node.root),
          errors: [],
          warnings: [],
        }
      end

      def multi_clause_transform(node)
        {
          type: "multi_clause",
          clauses: node.clauses.map { |clause| transform(clause) },
        }
      end

      def or_transform(node)
        {
          type: "or_node",
          left: transform(node.left),
          right: transform(node.right),
        }
      end

      def and_transform(node)
        {
          type: "and_node",
          left: transform(node.left),
          right: transform(node.right),
        }
      end

      def not_transform(node)
        {
          type: "not_node",
          operand: transform(node.operand),
        }
      end

      def fielded_transform(node)
        {
          type: "fielded",
          field: node.field,
          value: transform(node.value),
        }
      end

      def fielded_inequality_transform(node)
        {
          type: "fielded_inequality",
          field: node.field,
          operator: node.operator,
          value: transform(node.value),
        }
      end

      def fielded_range_transform(node)
        {
          type: "fielded_range",
          field: node.field,
          lower: transform(node.lower),
          upper: transform(node.upper),
        }
      end

      def phrase_transform(node)
        {
          type: "phrase",
          value: node.value,
        }
      end

      def term_transform(node)
        {
          type: "term",
          value: node.value,
        }
      end

      def terms_transform(node)
        {
          type: "terms",
          terms: node.terms.map { |t| transform(t) },
        }
      end
    end
  end
end