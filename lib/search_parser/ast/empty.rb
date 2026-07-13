# frozen_string_literal: true

require_relative "node"

module SearchParser
  module AST
    class Empty < Node
      @instance = nil

      def self.instance
        @instance ||= new
      end

      private_class_method :new

      def node_type
        :empty
      end

      def to_s
        "<empty>"
      end

      def ==(other)
        other.is_type?(:empty)
      end

      def deep_dup(&blk)
        self
      end
    end
  end
end