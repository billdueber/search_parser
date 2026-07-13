# frozen_string_literal: true

module SearchParser
  module AST
    class FieldedRange < Node
      attr_reader :field, :lower, :upper

      def initialize(field, lower, upper)
        @field = field
        @lower = lower.set_parent!(self)
        @upper = upper.set_parent!(self)
      end

      def node_type
        :fielded_range
      end

      def children
        [lower, upper]
      end

      def ==(other)
        other.is_type?(:fielded_range) &&
          field == other.field &&
          lower == other.lower &&
          upper == other.upper
      end

      def to_s
        "#{field}:[#{lower} TO #{upper}]"
      end

      def deep_dup(&blk)
        n = self.class.new(field, lower.deep_dup(&blk), upper.deep_dup(&blk))
        blk ? blk.call(n) : n
      end

      def printable_tree_structure
        {"#{field} <field>" => [">= #{lower.printable_tree_structure}",
                                "<= #{upper.printable_tree_structure}"]}
      end
    end
  end
end
