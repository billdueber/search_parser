# frozen_string_literal: true

require_relative "../../search_parser"
require_relative "../transformer"

module SearchParser
  class Transformer
    # Transforms a SearchParser AST into an OpenSearch Query DSL hash.
    #
    # Configuration:
    #   default_fields — Array of field names (with optional boost) used for
    #                    unfielded terms, e.g. ["title^4", "description"].
    #
    # Usage:
    #   t = SearchParser::Transformer::OpenSearch.new(default_fields: ["title^4", "body"])
    #   t.transform(SearchParser::Parser.new(fields: %w[title]).parse("cats"))
    #   # => { query: { multi_match: { query: "cats", fields: [...], type: "best_fields" } } }
    class OpenSearch < Transformer
      OPERATOR_MAP = {
        "<"  => :lt,
        "<=" => :lte,
        ">"  => :gt,
        ">=" => :gte,
      }.freeze

      def initialize(default_fields:, **kwargs)
        super(**kwargs)
        @default_fields = Array(default_fields)
      end

      private

      attr_reader :default_fields

      # True when a transformed hash is a bare range clause that belongs in
      # bool.filter rather than bool.must.
      def range_clause?(hash)
        hash.key?(:range)
      end

      # -----------------------------------------------------------------------
      # Top-level node transforms
      # -----------------------------------------------------------------------

      # Wraps the root transform in { query: ... }.  If the entire query is a
      # bare range clause, hoists it into bool.filter so it does not affect
      # scoring.
      def search_transform(node)
        inner = transform(node.root)
        inner = { bool: { filter: [inner] } } if range_clause?(inner)
        { query: inner }
      end

      def empty_transform(_node)
        { match_none: {} }
      end

      # Single unfielded word → multi_match best_fields across default fields.
      def term_transform(node)
        {
          multi_match: {
            query:  node.value,
            fields: default_fields,
            type:   "best_fields",
          },
        }
      end

      # Adjacent unfielded words with no explicit operator → multi_match with
      # operator:or when there are multiple terms (any may match).
      # Single-word Terms omit the operator, matching Term semantics.
      def terms_transform(node)
        q = {
          multi_match: {
            query:  node.terms.map(&:value).join(" "),
            fields: default_fields,
            type:   "best_fields",
          },
        }
        q[:multi_match][:operator] = "or" if node.terms.size > 1
        q
      end

      # Double-quoted string → multi_match phrase across default fields.
      def phrase_transform(node)
        {
          multi_match: {
            query:  node.value,
            fields: default_fields,
            type:   "phrase",
          },
        }
      end

      # field:value — delegate entirely to transform_in_field; no extra wrapper.
      def fielded_transform(node)
        transform_in_field(node.field, node.value)
      end

      # Explicit AND: scoring children → must, range children → filter.
      # Omits each key when its list is empty.
      def and_transform(node)
        left  = transform(node.left)
        right = transform(node.right)
        scoring = [left, right].reject { |c| range_clause?(c) }
        ranges  = [left, right].select { |c| range_clause?(c) }

        bool = {}
        bool[:must]   = scoring unless scoring.empty?
        bool[:filter] = ranges  unless ranges.empty?
        { bool: bool }
      end

      # Explicit OR: both children in should, minimum_should_match: 1.
      def or_transform(node)
        {
          bool: {
            should:               [transform(node.left), transform(node.right)],
            minimum_should_match: 1,
          },
        }
      end

      # Explicit NOT: operand in must_not, no positive criteria.
      def not_transform(node)
        { bool: { must_not: [transform(node.operand)] } }
      end

      # Adjacent independent clauses (no explicit operator between them) →
      # should with minimum_should_match: 1.
      def multi_clause_transform(node)
        {
          bool: {
            should:               node.clauses.map { |c| transform(c) },
            minimum_should_match: 1,
          },
        }
      end

      # field:[op value] → bare range clause.
      # Placement (filter vs must vs should) is determined by the parent
      # context via range_clause? detection.
      def fielded_inequality_transform(node)
        op_key = OPERATOR_MAP.fetch(node.operator)
        { range: { node.field => { op_key => node.value.value } } }
      end

      # field:[lower TO upper] → bare range clause with gte + lte.
      def fielded_range_transform(node)
        { range: { node.field => { gte: node.lower.value, lte: node.upper.value } } }
      end

      # -----------------------------------------------------------------------
      # Field threading
      #
      # When a Fielded node wraps child nodes, all descendants must emit
      # single-field queries against that field instead of multi_match.
      # The field name is passed explicitly through the call signature so no
      # mutable instance variable is needed.
      # -----------------------------------------------------------------------

      def transform_in_field(field, node)
        case node
        when AST::Phrase  # must precede AST::Term — Phrase inherits from Term
          { match_phrase: { field => { query: node.value } } }
        when AST::Term
          { match: { field => { query: node.value } } }
        when AST::Terms
          q = { match: { field => { query: node.terms.map(&:value).join(" ") } } }
          q[:match][field][:operator] = "or" if node.terms.size > 1
          q
        when AST::AndNode
          { bool: { must: [transform_in_field(field, node.left),
                           transform_in_field(field, node.right)] } }
        when AST::OrNode
          {
            bool: {
              should:               [transform_in_field(field, node.left),
                                     transform_in_field(field, node.right)],
              minimum_should_match: 1,
            },
          }
        when AST::NotNode
          { bool: { must_not: [transform_in_field(field, node.operand)] } }
        when AST::MultiClause
          {
            bool: {
              should:               node.clauses.map { |c| transform_in_field(field, c) },
              minimum_should_match: 1,
            },
          }
        else
          # Fallback: FieldedInequality / FieldedRange carry their own field;
          # delegate to the normal transform path.
          transform(node)
        end
      end
    end
  end
end
