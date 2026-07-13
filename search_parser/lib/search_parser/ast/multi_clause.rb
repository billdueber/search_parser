# frozen_string_literal: true

module SearchParser
  module AST
    class MultiClause < Node
      attr_reader :clauses

      def initialize(clauses)
        @clauses = clauses.map { |c| c.set_parent!(self) }
      end

      def node_type
        :multi_clause
      end

      def children
        clauses
      end

      def ==(other)
        other.is_type?(:multi_clause) &&
          clauses.size == other.clauses.size &&
          clauses.zip(other.clauses).all? { |a, b| a == b }
      end

      def to_s
        clauses.map(&:to_s).join(" ")
      end

      def deep_dup(&blk)
        n = self.class.new(clauses.map { |c| c.deep_dup(&blk) })
        blk ? blk.call(n) : n
      end
    end
  end
end
