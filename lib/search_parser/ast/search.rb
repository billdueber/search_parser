# frozen_string_literal: true

module SearchParser
  module AST
    class Search < Node

      attr_reader :raw_input, :root

      def initialize(raw_input)
        @raw_input = raw_input
      end

      def root=(node)
        @root = node.set_parent!(self)
      end

      def node_type
        :search
      end

      def children
        root ? [root] : []
      end

      def ==(other)
        other.is_type?(:search) &&
          raw_input == other.raw_input &&
          root == other.root
      end

      def to_s
        root ? root.to_s : raw_input
      end

      def deep_dup(&blk)
        n = self.class.new(raw_input)
        n.root = root.deep_dup(&blk) if root
        blk ? blk.call(n) : n
      end
    end
  end
end
