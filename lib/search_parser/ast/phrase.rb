# frozen_string_literal: true

require_relative "term"

module SearchParser
  module AST
    class Phrase < Term
      def node_type
        :phrase
      end

      def ==(other)
        other.is_type?(:phrase) && value == other.value
      end

      def to_s
        %("#{value}")
      end
    end
  end
end