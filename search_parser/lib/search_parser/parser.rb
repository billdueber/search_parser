# frozen_string_literal: true

require "strscan"

module SearchParser
  class Parser
    OPERATORS = %w[AND OR NOT].freeze

    # Internal token triple: type (Symbol), value (String), pos (Integer character offset).
    Token = Struct.new(:type, :value, :pos)

    attr_reader :fields, :tokens, :pos

    # +fields+ must be a non-empty array of recognised field names.
    # Raises +ArgumentError+ immediately if the list is empty; every word
    # followed by a colon would otherwise be silently treated as a field
    # prefix, which is surprising behaviour that should be opted in to
    # explicitly rather than being the default.
    def initialize(fields:)
      raise ArgumentError, "fields must not be empty; pass at least one field name" if fields.empty?
      @fields = fields.map(&:to_s).freeze
      @field_prefix_re = /(?:#{@fields.map { |f| Regexp.escape(f) }.join("|")}):/
    end

    def parse(input)
      @search = AST::Search.new(input)
      @tokens = tokenize(input)
      @pos = 0
      result = parse_multi_clause
      expect_end
      @search.root = result
      @search
    end

    private

    # ---- Tokenizer ----
    #
    # Terms are permissive: any non-whitespace run that doesn't start a
    # special construct is a WORD.  Hyphens have no syntactic meaning and are
    # absorbed into WORD tokens like any other punctuation.

    def tokenize(input)
      tokens = []
      s = StringScanner.new(input)

      until s.eos?
        s.skip(/\s+/)
        break if s.eos?
        char_pos = s.pos

        case
        when s.scan(@field_prefix_re)
          tokens << Token.new(:FIELD_PREFIX, s.matched, char_pos)
        when s.scan(/"[^"]*"/)
          tokens << Token.new(:PHRASE, s.matched[1..-2], char_pos)
        when s.scan(/\(/)
          tokens << Token.new(:LPAREN, "(", char_pos)
        when s.scan(/\)/)
          tokens << Token.new(:RPAREN, ")", char_pos)
        when s.scan(/\[/)
          tokens << Token.new(:LBRACKET, "[", char_pos)
        when s.scan(/\]/)
          tokens << Token.new(:RBRACKET, "]", char_pos)
        when s.scan(/[^\s()\[\]]+/)
          raw = s.matched
          if OPERATORS.include?(raw)
            tokens << Token.new(:OP, raw, char_pos)
          else
            tokens << Token.new(:WORD, raw, char_pos)
          end
        else
          raise UnexpectedCharacterError.new(
            character: s.peek(1),
            position: s.pos
          )
        end
      end

      tokens
    end

    # ---- Token Lookup ----

    # Return the token at +offset+ positions ahead of the current position
    # without consuming it.
    def peek_at(offset = 0)
      @tokens[@pos + offset]
    end

    def peek
      peek_at
    end

    def advance
      @pos += 1
    end

    def expect(type, value = nil)
      token = peek

      unless token
        raise eoi_error_for(type),
              "Expected #{label_for(type)}, got end of input"
      end

      unless token.type == type
        raise wrong_type_error_for(type),
              "Expected #{label_for(type)}, got #{token.type} (#{token.value}) " \
              "at position #{token.pos}"
      end

      if value && token.value != value
        raise Error,
              "Expected #{label_for(type)} #{value.inspect}, got #{token.value.inspect} " \
              "at position #{token.pos}"
      end

      advance
      token.value
    end

    # Map token types to human-readable labels for error messages.
    def label_for(type)
      LABELS.fetch(type, type.to_s)
    end

    LABELS = {
      FIELD_PREFIX: "a field prefix (field name + colon)",
      RPAREN:       "closing ')'",
      RBRACKET:     "closing ']'",
      WORD:         "a search term",
      PHRASE:       "a double-quoted phrase",
      LBRACKET:     "opening '['",
      OP:           "a boolean operator (AND, OR, NOT)",
      LPAREN:       "opening '('",
    }.freeze

    # Error class for end-of-input when expecting the given token type.
    # Only RPAREN and RBRACKET are guarded call sites (actual user errors);
    # the rest are purely defensive and fall back to Error.
    ERRORS_EOI = {
      RPAREN:   MissingCloseParenError,
      RBRACKET: MissingCloseBracketError,
    }.freeze

    def eoi_error_for(type)
      ERRORS_EOI.fetch(type) { Error }
    end

    # Error class for wrong-token-type when expecting the given type.
    ERRORS_WRONG_TYPE = {
      RPAREN:   ExpectedCloseParenError,
      RBRACKET: ExpectedCloseBracketError,
    }.freeze

    def wrong_type_error_for(type)
      ERRORS_WRONG_TYPE.fetch(type) { Error }
    end

    def expect_end
      token = peek
      return unless token
      raise TrailingContentError,
            "Unexpected #{label_for(token.type)} #{token.value.inspect} " \
            "after end of expression at position #{token.pos}"
    end

    # ---- Grammar ----
    #
    # expression  := multi_clause
    #
    # multi_clause := or_expr or_expr+
    #               | or_expr
    #
    # or_expr     := and_expr (OR and_expr)*
    # and_expr    := not_expr (AND not_expr)*
    #
    # not_expr    := NOT not_expr
    #              | primary
    #
    # primary     := FIELD_PREFIX fielded_value
    #               | PHRASE
    #               | LPAREN multi_clause RPAREN
    #               | term_run
    #
    # fielded_value := LBRACKET raw_text RBRACKET              -> Fielded / inequality / range
    #                 | LPAREN multi_clause RPAREN              -> Fielded
    #                 | PHRASE                                  -> Fielded(Phrase)
    #                 | term_run                                -> Fielded(Terms)
    #
    # term_run    := (WORD | LBRACKET | RBRACKET)+             -> Terms node

    def parse_multi_clause
      clauses = [parse_or_expr]

      while peek && peek.type != :RPAREN
        clauses << parse_or_expr
      end

      clauses.size == 1 ? clauses.first : AST::MultiClause.new(clauses)
    end

    def parse_or_expr
      left = parse_and_expr
      while peek&.type == :OP && peek.value == "OR"
        advance
        right = parse_and_expr
        left = AST::OrNode.new(left, right)
      end
      left
    end

    def parse_and_expr
      left = parse_not_expr
      while peek&.type == :OP && peek.value == "AND"
        advance
        right = parse_not_expr
        left = AST::AndNode.new(left, right)
      end
      left
    end

    def parse_not_expr
      if peek&.type == :OP && peek.value == "NOT"
        advance
        AST::NotNode.new(parse_not_expr)
      else
        parse_primary
      end
    end

    # primary := FIELD_PREFIX fielded_value | PHRASE | LPAREN multi_clause RPAREN | term_run
    def parse_primary
      if peek&.type == :FIELD_PREFIX
        field_name = expect(:FIELD_PREFIX).sub(/:$/, "")
        node, consumed = FieldedParser.parse_on(
          field_name, @tokens, @pos, fields: @fields
        )
        @pos += consumed
        node
      elsif peek&.type == :PHRASE
        AST::Phrase.new(expect(:PHRASE))
      elsif peek&.type == :LPAREN
        advance
        inner = parse_multi_clause
        expect(:RPAREN)
        inner
      elsif peek&.type == :WORD || peek&.type == :LBRACKET || peek&.type == :RBRACKET
        parse_term_run
      else
        raise ExpectedTermError,
              "Expected a search term, phrase, '(', or fielded search, " \
              "got #{peek&.type} (#{peek&.value}) at position #{peek&.pos}"
      end
    end

    # Parse a run of one or more terms.  Brackets that don't follow a
    # field prefix (i.e. stray [ and ]) are absorbed as regular terms.
    def parse_term_run
      terms = []
      while peek && (peek.type == :WORD || peek.type == :LBRACKET || peek.type == :RBRACKET)
        terms << AST::Term.new(expect(peek.type))
      end
      AST::Terms.new(terms)
    end
  end
end
