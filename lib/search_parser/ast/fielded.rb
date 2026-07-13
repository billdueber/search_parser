# frozen_string_literal: true

module SearchParser
  module AST
    class Fielded < Node
      attr_reader :field, :value

      def initialize(field, value)
        @field = field
        @value = value.set_parent!(self)
      end

      def node_type
        :fielded
      end

      def children
        [value]
      end

      def ==(other)
        other.is_type?(:fielded) && field == other.field && value == other.value
      end

      def to_s
        "#{field}:(#{value})"
      end

      def deep_dup(&blk)
        n = self.class.new(field, value.deep_dup(&blk))
        blk ? blk.call(n) : n
      end

      def printable_tree_structure
        {"#{field} <field>" => [value.printable_tree_structure]}
      end
    end
  end
end
