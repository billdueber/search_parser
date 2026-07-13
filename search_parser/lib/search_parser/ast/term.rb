# frozen_string_literal: true

module SearchParser
  module AST
    class Term < Node
      attr_reader :value

      def initialize(value)
        @value = value
      end

      def node_type
        :term
      end

      def inspect
        "<#{node_name} #{value}>"
      end

      def ==(other)
        other.is_type?(:term) && value == other.value
      end

      def to_s
        value
      end

      def deep_dup(&blk)
        n = self.class.new(value)
        blk ? blk.call(n) : n
      end
    end
  end
end
