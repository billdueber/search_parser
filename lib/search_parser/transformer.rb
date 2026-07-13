require_relative "../search_parser"
require_relative "transformer/search_string"
require_relative "transformer/json_struct"

module SearchParser

  # An abstract class from which to derive transformers
  class Transformer

    def initialize(**kwargs)
      @settings = kwargs
    end

    def transform(node)
      case node
      when AST::Search
        search_transform(node)
      when AST::MultiClause
        multi_clause_transform(node)
      when AST::AndNode
        and_transform(node)
      when AST::OrNode
        or_transform(node)
      when AST::NotNode
        not_transform(node)
      when AST::Fielded
        fielded_transform(node)
      when AST::FieldedInequality
        fielded_inequality_transform(node)
      when AST::FieldedRange
        fielded_range_transform(node)
      when AST::Phrase
        phrase_transform(node)
      when AST::Term
        term_transform(node)
      when AST::Terms
        terms_transform(node)
      when AST::Empty
        empty_transform(node)
      else
        raise ArgumentError, "Unsupported AST node: #{node.class}"
      end
    end

    private

    def empty_transform(node)
      ""
    end
  end
end