# frozen_string_literal: true

module SearchParser
  # Parses the value after a FIELD_PREFIX token.
  #
  # A Parser subclass that shares the token stream via a class-method
  # factory (#parse_on).  Inherits +peek/advance/expect+, the operator
  # precedence methods (+parse_or_expr+, +parse_and_expr+, ...), and
  # error helpers.  The main Parser instantiates a FieldedParser,
  # copies +@tokens+ and +@pos+ into it, and syncs +@pos+ back after
  # the fielded value is consumed.
  class FieldedParser < Parser
    # Parse a fielded value starting at +start_pos+ in +tokens+.
    # Returns +[ast_node, tokens_consumed]+.
    def self.parse_on(field_name, tokens, start_pos, fields:)
      fp = new(fields: fields)
      fp.instance_variable_set(:@tokens, tokens)
      fp.instance_variable_set(:@pos, start_pos)
      result = fp.parse_fielded_value(field_name)
      consumed = fp.pos - start_pos
      [result, consumed]
    end

    # Entry point: choose parse path based on the first token after the
    # field prefix.
    def parse_fielded_value(field_name) # rubocop:disable Metrics/MethodLength
      @current_field_name = field_name

      case peek&.type
      when :LBRACKET
        parse_bracket_content(field_name)
      when :LPAREN
        advance
        inner = parse_multi_clause
        expect(:RPAREN)
        AST::Fielded.new(field_name, inner)
      when :PHRASE
        AST::Fielded.new(field_name, AST::Phrase.new(expect(:PHRASE)))
      when :WORD
        AST::Fielded.new(field_name, parse_term_run)
      when :FIELD_PREFIX
        raise NestedFieldedSearchError.new(
          outer_field: field_name,
          inner_field: peek.value.sub(/:$/, ""),
          position:    peek.pos
        )
      else
        pos_desc = peek ?
          "got #{peek.type} (#{peek.value}) at position #{peek.pos}" :
          "got end of input"
        raise ExpectedFieldValueError,
              "Expected a field value after #{field_name}:, #{pos_desc}"
      end
    end

    # Override primary so that any FIELD_PREFIX encountered inside a
    # parenthesised sub-expression (e.g. +title:(bill OR author:mike)+)
    # raises NestedFieldedSearchError instead of creating yet another
    # FieldedParser.
    def parse_primary
      if peek&.type == :FIELD_PREFIX
        raise NestedFieldedSearchError.new(
          outer_field: @current_field_name,
          inner_field: peek.value.sub(/:$/, ""),
          position:    peek.pos
        )
      end

      super
    end

    # Term runs inside fielded values only include WORD tokens.
    # (LBRACKET/RBRACKET are handled by #parse_bracket_content, not
    # as terms.)
    def parse_term_run
      terms = [AST::Term.new(expect(:WORD))]
      while peek&.type == :WORD
        terms << AST::Term.new(expect(:WORD))
      end
      AST::Terms.new(terms)
    end

    private

    # Parse content inside +field_name:[ ... ]+ using regexes on the
    # raw bracketed text.
    def parse_bracket_content(field_name)
      expect(:LBRACKET)
      content = collect_bracket_content
      expect(:RBRACKET)

      if content.empty?
        raise EmptyBracketExpressionError,
              "Bracket expression for field #{field_name.inspect} is empty"
      end

      # Inequality: op followed by optional whitespace, then the rest.
      # Must have non-empty value after op to avoid matching "<=" as op="<" value="=".
      if (m = content.match(/^(<=|>=|<|>)\s*(.*)$/)) && !m[2].empty?
        AST::FieldedInequality.new(field_name, m[1], wrap_value(m[2]))
      # Range: left + "TO" + right.
      elsif (m = content.match(/^(.+?)\s+TO\s+(.+)$/))
        AST::FieldedRange.new(field_name, wrap_value(m[1]), wrap_value(m[2]))
      else
        # Plain bracket value.
        AST::Fielded.new(field_name, wrap_value(content))
      end
    end

    # Collect all token values between the current position and the
    # next RBRACKET into a single space-joined string.
    def collect_bracket_content
      parts = []
      while peek && peek.type != :RBRACKET
        parts << expect(peek.type)
      end
      parts.join(" ")
    end

    # Wrap a string as a Term (no internal space) or Phrase (has space).
    def wrap_value(str)
      str = str.strip
      return AST::Term.new(str) unless str.include?(" ")

      AST::Phrase.new(str)
    end
  end
end