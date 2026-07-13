# frozen_string_literal: true

require "tty-tree"

module SearchParser
  module AST
    class Node
      # Parent node in the AST tree, or nil if this is the root.
      attr_accessor :parent

      # @abstract Subclass must implement to return a symbol identifying
      #   the node type (:and, :or, :not, :term, :terms, :phrase,
      #   :fielded, :fielded_range, :fielded_inequality, :multi_clause,
      #   :search, :empty).
      def node_type
        raise NotImplementedError, "#{self.class} must implement node_type"
      end

      # Is this node of the given type?
      # @param type [Symbol] the type symbol to check
      def is_type?(type)
        node_type == type.to_sym
      end

      # Assign this node's parent. Returns self for chaining.
      def set_parent!(parent)
        @parent = parent
        self
      end

      # The immediate children of this node.
      # Override in nodes that have children (returning an Array).
      # Leaf nodes return an empty array by default.
      def children
        []
      end

      # All descendants (children + grandchildren + ...), depth-first,
      # excluding self.
      def descendants
        children.flat_map(&:flatten)
      end

      # Self followed by all descendants, depth-first.
      def flatten
        descendants.unshift(self)
      end

      # Human-readable class name (e.g. "AndNode", "Term").
      def node_name
        self.class.to_s.split("::").last
      end

      def inspect
        "<#{node_name}>"
      end

      # Nested structure for tree rendering. Leaf nodes return a string;
      # container nodes return a hash with one key (the label) mapping to
      # an array of child structures.
      def printable_tree_structure
        if children.any?
          {node_name => children.map(&:printable_tree_structure)}
        else
          inspect
        end
      end

      # Render the tree to stdout using TTY::Tree.
      def print_tree
        structure = printable_tree_structure
        if structure.is_a?(String)
          puts structure
        else
          puts TTY::Tree.new(structure).render
        end
      end

      # @abstract Subclass must implement for string representation.
      def to_s
        raise NotImplementedError, "#{self.class} must implement to_s"
      end

      # Structural equality — subclasses override for type-specific
      # comparisons. Leaf default: same class and same to_s.
      def ==(other)
        other.class == self.class && other.to_s == to_s
      end

      alias eql? ==

      # Perform a deep duplication, creating new objects for self and all
      # descendants. If a block is given it is called post-order on every
      # newly constructed node, and its return value replaces that node.
      # @abstract
      # @return [Node]
      def deep_dup(&blk)
        raise NotImplementedError, "#{self.class} must implement deep_dup"
      end
    end
  end
end
