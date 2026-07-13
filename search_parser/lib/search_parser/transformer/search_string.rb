# frozen_string_literal: true

require_relative "../../search_parser"
require_relative "../transformer"

module SearchParser
  class Transformer
    class SearchString < Transformer


      private

      def search_transform(node)
        transform(node.root)
      end

      def multi_clause_transform(node)
        "(#{node.clauses.map { |clause| transform(clause) }.join(' ')})"
      end

      def or_transform(node)
        "(#{transform(node.left)} OR #{transform(node.right)})"
      end

      def and_transform(node)
        "(#{transform(node.left)} AND #{transform(node.right)})"
      end

      def not_transform(node)
        "(NOT #{transform(node.operand)})"
      end

      def fielded_transform(node)
        "#{node.field}:(#{transform(node.value)})"
      end

      def fielded_inequality_transform(node)
        "#{node.field}:[#{node.operator} #{transform(node.value)}]"
      end

      def fielded_range_transform(node)
        "#{node.field}:[#{transform(node.lower)} TO #{transform(node.upper)}]"
      end

      def phrase_transform(node)
        %("#{node.value}")
      end

      def term_transform(node)
        node.value
      end

      def terms_transform(node)
        node.terms.map { |t| transform(t) }.join(" ")
      end
    end
  end
end