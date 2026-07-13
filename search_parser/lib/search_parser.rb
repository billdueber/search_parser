# frozen_string_literal: true

require_relative "search_parser/version"

module SearchParser
  class Error < StandardError; end

  # Base class for all parse errors. Still usable as a catch-all.
  class ParseError < Error; end

  # ---------------------------------------------------------------------------
  # Tokenizer errors
  # ---------------------------------------------------------------------------

  # Encountered a character that cannot start any valid token.
  class UnexpectedCharacterError < ParseError
    attr_reader :character, :position

    def initialize(character:, position:)
      @character = character
      @position = position
      super("Unexpected character #{character.inspect} at position #{position}")
    end
  end

  # ---------------------------------------------------------------------------
  # Missing-close errors (end of input before closing delimiter)
  # ---------------------------------------------------------------------------

  # An opening +( ... )+ was found but the closing +)+ was never reached.
  class MissingCloseParenError < ParseError; end

  # An opening +[ ... ]+ was found but the closing +]+ was never reached.
  class MissingCloseBracketError < ParseError; end

  # ---------------------------------------------------------------------------
  # Wrong-token errors (found something other than the closing delimiter)
  # ---------------------------------------------------------------------------

  # Found a token that is not the expected closing +)+ for a parenthesised
  # expression.
  class ExpectedCloseParenError < ParseError; end

  # Found a token that is not the expected closing +]+ for a bracket
  # expression.
  class ExpectedCloseBracketError < ParseError; end

  # ---------------------------------------------------------------------------
  # Expression-structure errors
  # ---------------------------------------------------------------------------

  # Extra tokens were found after the entire expression was fully parsed.
  class TrailingContentError < ParseError; end

  # A search term, phrase, parenthesised expression, or fielded search was
  # expected but something else was found.
  class ExpectedTermError < ParseError; end

  # A value (term run, phrase, parenthesised expression, or bracket range) was
  # expected after a field name and colon but something else was found.
  class ExpectedFieldValueError < ParseError; end

  # A fielded search was attempted inside the value of another fielded search.
  # +outer_field+ is the enclosing field; +inner_field+ is the nested one.
  class NestedFieldedSearchError < ParseError
    attr_reader :outer_field, :inner_field, :position

    def initialize(outer_field:, inner_field:, position:)
      @outer_field = outer_field
      @inner_field = inner_field
      @position = position
      super(
        "Tried to search on #{inner_field.inspect} inside fielded search " \
        "on #{outer_field.inspect} at position #{position}"
      )
    end
  end

  # A bracket expression (+field:[...]+) has content that is neither an
  # inequality (+,+ etc.) nor a range (+-+ / +TO+).
  class InvalidBracketContentError < ParseError; end

  # An unexpected token was encountered while collecting terms inside a
  # bracket expression (or the input ended prematurely).
  class UnexpectedTokenInBracketError < ParseError; end

  # A bracket expression (+field:[]+) is completely empty.
  class EmptyBracketExpressionError < ParseError; end
end

require_relative "search_parser/ast/node"
require_relative "search_parser/ast/term"
require_relative "search_parser/ast/terms"
require_relative "search_parser/ast/phrase"
require_relative "search_parser/ast/and_node"
require_relative "search_parser/ast/or_node"
require_relative "search_parser/ast/not_node"
require_relative "search_parser/ast/fielded"
require_relative "search_parser/ast/fielded_inequality"
require_relative "search_parser/ast/fielded_range"
require_relative "search_parser/ast/multi_clause"
require_relative "search_parser/ast/empty"
require_relative "search_parser/ast/search"
require_relative "search_parser/parser"
require_relative "search_parser/fielded_parser"
require_relative "search_parser/transformer"

