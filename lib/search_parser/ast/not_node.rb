# frozen_string_literal: true

module SearchParser
  module AST
    class NotNode < Node
      attr_reader :operand

      def initialize(operand)
        @operand = operand.set_parent!(self)
      end

      def node_type
        :not
      end

      def children
        [operand]
      end

      def ==(other)
        other.is_type?(:not) && operand == other.operand
      end

      def to_s
        "NOT #{operand}"
      end

      def deep_dup(&blk)
        n = self.class.new(operand.deep_dup(&blk))
        blk ? blk.call(n) : n
      end
    end
  end
end
