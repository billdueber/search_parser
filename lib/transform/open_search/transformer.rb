# frozen_string_literal: true

require_relative "../search_string/transformer"

module Transformer
  class OpenSearch
    class Transformer < Transform::SearchString::Transformer

      # @overload tokens_transform()
      def tokens_transform(node)
        node.to_s
      end

      # @overload or_transform()
      def or_transform(node)
        {
          should: [
            @klass.new(node.left).transform, @klass.new(node.right).transform
          ]
        }
      end

      # @overload and_transform
      def and_transform(node)
        {
          must: [ @klass.new(node.left), @klass.new(node.right)]
        }
      end

      # @overload not_transform
      def not_transform(node)
        {
          must_not: [node.transform]
        }
      end
    end

  end
end
