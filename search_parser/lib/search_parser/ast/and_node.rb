# frozen_string_literal: true

require_relative "or_node"

module SearchParser
  module AST
    class AndNode < OrNode
      def node_type
        :and
      end

      def ==(other)
        other.is_type?(:and) && left == other.left && right == other.right
      end

      def to_s
        "(#{left} AND #{right})"
      end
    end
  end
end