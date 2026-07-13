# frozen_string_literal: true

module SearchParser
  module AST
    class FieldedInequality < Node
      attr_reader :field, :operator, :value

      def initialize(field, operator, value)
        @field = field
        @operator = operator
        @value = value.set_parent!(self)
      end

      def node_type
        :fielded_inequality
      end

      def children
        [value]
      end

      def ==(other)
        other.is_type?(:fielded_inequality) &&
          field == other.field &&
          operator == other.operator &&
          value == other.value
      end

      def to_s
        "#{field}:[#{operator} #{value}]"
      end

      def deep_dup(&blk)
        n = self.class.new(field, operator, value.deep_dup(&blk))
        blk ? blk.call(n) : n
      end

      def printable_tree_structure
        {"#{field} <field>" => [value.printable_tree_structure]}
      end
    end
  end
end
