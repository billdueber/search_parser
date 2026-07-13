# frozen_string_literal: true

module SearchParser
  module AST
    class Terms < Node
      attr_reader :terms

      # @terms is Array<Term | Phrase>
      def initialize(terms)
        @terms = terms.map { |t| t.set_parent!(self) }
      end

      def node_type
        :terms
      end

      def children
        terms
      end

      def ==(other)
        other.is_type?(:terms) && terms == other.terms
      end

      def to_s
        terms.map(&:value).join(" ")
      end

      def printable_tree_structure
        if terms.size == 1
          terms.first.printable_tree_structure
        else
          super
        end
      end

      def deep_dup(&blk)
        n = self.class.new(terms.map { |t| t.deep_dup(&blk) })
        blk ? blk.call(n) : n
      end
    end
  end
end