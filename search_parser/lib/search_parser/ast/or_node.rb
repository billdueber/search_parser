# frozen_string_literal: true

module SearchParser
  module AST
    class OrNode < Node
      attr_reader :left, :right

      def initialize(left, right)
        @left = left.set_parent!(self)
        @right = right.set_parent!(self)
      end

      def node_type
        :or
      end

      def children
        [left, right]
      end

      def ==(other)
        other.is_type?(:or) && left == other.left && right == other.right
      end

      def to_s
        "(#{left} OR #{right})"
      end

      def deep_dup(&blk)
        n = self.class.new(left.deep_dup(&blk), right.deep_dup(&blk))
        blk ? blk.call(n) : n
      end
    end
  end
end
