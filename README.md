# SearchParser

A parser for a basic search query language with OpenSearch/ElasticSearch target.

## Installation

```bash
bundle add search_parser
```

## Usage

### Basic Search Parsing

```ruby
require 'search_parser'

# Parse a simple search query
parser = SearchParser::Parser.new(fields: ['title', 'content'])
search = parser.parse('hello world')
puts search.to_s  # => "hello world"

# Parse a complex query with operators
complex_query = parser.parse('title:(ruby AND testing) OR content:(advanced NOT basics)')
puts complex_query.to_s
# => "title:(ruby AND testing) OR content:(advanced NOT basics)"
```

### Fielded Searches

```ruby
# Search with specific field
fielded = parser.parse('title:ruby')
puts fielded.root.class          # => SearchParser::AST::Fielded
puts fielded.root.field          # => "title"
puts fielded.root.value.to_s    # => "ruby"

# Fielded search with parenthesized expression
fielded_expr = parser.parse('title:(hello OR world)')
puts fielded_expr.root.value.to_s  # => "(hello OR world)"
```

### Quoted Phrases

```ruby
# Search with phrase
phrase_search = parser.parse('"hello world"')
puts phrase_search.root.class     # => SearchParser::AST::Phrase
puts phrase_search.root.value     # => "hello world"

# Fielded phrase
fielded_phrase = parser.parse('title:"ruby on rails"')
puts fielded_phrase.root.value    # => "(\"ruby on rails\")"
```

### Boolean Operators

```ruby
# AND queries
and_query = parser.parse('a AND b')
puts and_query.root.class        # => SearchParser::AST::AndNode

# OR queries
or_query = parser.parse('a OR b')
puts or_query.root.class         # => SearchParser::AST::OrNode

# NOT queries
not_query = parser.parse('a NOT b')
puts not_query.root.class        # => SearchParser::AST::NotNode

# Complex nesting
nested = parser.parse('a AND (b OR c)')
puts nested.to_s                 # => "(a AND (b OR c))"
```

### Fielded Injections and Ranges

```ruby
# Fielded range queries
range_query = parser.parse('count:[10 TO 100]')
puts range_query.root.class      # => SearchParser::AST::FieldedRange
puts range_query.root.lower      # => "10"
puts range_query.root.upper      # => "100"

# Fielded inequality
inequality = parser.parse('price:[> 50]')
puts inequality.root.class       # => SearchParser::AST::FieldedInequality
puts inequality.root.operator     # => ">"

# Multiple fields
multi_field = parser.parse('title:test AND content:ruby')
puts multi_field.root.class      # => SearchParser::AST::AndNode
puts multi_field.root.left.field  # => "title"
puts multi_field.root.right.field # => "content"
```

### Using the Result

The parsed result contains a `Search` object with:

```ruby
search = parser.parse('title:ruby OR content:rails')

# Access the parsed structure
search.root           # => AST node (AndNode/OrNode/etc)
search.raw_input      # => "title:ruby OR content:rails"
search.to_s           # => "title:ruby OR content:rails"

# Traverse the AST
search.root.children  # => Array of child nodes
search.root.node_type # => :or (for OR queries)

# Convert to different output formats via transformers
transformer = SearchParser::Transformer::OpenSearch.new
json_query = transformer.transform(search)
```

### Error Handling

```ruby
begin
  parser.parse('title:(ruby')
rescue SearchParser::ParseError => e
  puts "Parse error: #{e.message}"
  puts "Position: #{e.position}" if e.respond_to?(:position)
end
```

Error types include:
- `UnexpectedCharacterError`
- `MissingCloseParenError`
- `MissingCloseBracketError`
- `ExpectedCloseParenError`
- `ExpectedCloseBracketError`
- `TrailingContentError`
- `ExpectedTermError`
- `ExpectedFieldValueError`
- `NestedFieldedSearchError`
- `InvalidBracketContentError`
- `UnexpectedTokenInBracketError`
- `EmptyBracketExpressionError`

### Common Patterns

#### Search Tips

```ruby
# Use phrases for exact matches
parser.parse('"full sentence"')

# Use field prefixes for scoped searches
parser.parse('author:"John Doe"')

# Combine operators for complex queries
parser.parse('(completed:yes OR status:pending) AND priority:high')

# Range searches
parser.parse('created:[2024-01-01 TO 2024-12-31]')
```

#### Working with Multiple Fields

```ruby
parser = SearchParser::Parser.new(fields: ['author', 'title', 'tags', 'content'])

# Field validation (invalid fields become terms)
parser.parse('invalid:term')  # This is a term, not a fielded search
parser.parse('author:test')  # This is a valid fielded search

# Field detection
query = parser.parse('title:ruby OR content:rails')
puts query.root.is_type?(:fielded)  # => false for root, true for children
```

### Configuration

#### Constructor Options

```ruby
# Minimum required: array of valid field names
parser = SearchParser::Parser.new(fields: ['title', 'content', 'author'])

# Fields are case-insensitive but preserved as provided
parser.parse('Title:ruby')  # field: "Title"
```

### AST Structure

The parser creates an abstract syntax tree with these node types:

- `Search` - Root node containing the entire parsed input
- `Fielded` - Fielded search (field:value)
- `FieldedRange` - Range query (field:[lower TO upper])
- `FieldedInequality` - Inequality query (field:[operator value])
- `AndNode` - AND expression
- `OrNode` - OR expression
- `NotNode` - NOT expression
- `Phrase` - Double-quoted phrase
- `Term` - Single word
- `Terms` - Multiple terms (implicit AND)
- `MultiClause` - Parenthesized sub-expressions
- `Empty` - Empty query

### Integration with Transformers

```ruby
# OpenSearch transformer
opensearch_transformer = SearchParser::Transformer::OpenSearch.new
result = opensearch_transformer.transform(search)

# JSON structure transformer
json_transformer = SearchParser::Transformer::JsonStruct.new
json_result = json_transformer.transform(search)

# Search string transformer
search_string_transformer = SearchParser::Transformer::SearchString.new
search_string = search_string_transformer.transform(search)
```

### Performance Considerations

- Parse once, transform multiple times (AST is immutable)
- Field prefixes are validated during initialization
- Complex queries are cached in the AST for efficient traversal

### Testing

```bash
# Run all specs
bundle exec rake spec

# Run integration tests (requires OpenSearch)
bundle exec rake integration
```

### Advanced Usage

```ruby
# Use with custom transformers
class CustomTransformer < SearchParser::Transformer
  def term_transform(node)
    "TERM_#{node.value.upcase}"
  end
end

custom = CustomTransformer.new
transformed = custom.transform(search)
```

## API Reference

The main classes and methods are documented inline with YARD comments. Use `rdoc` or `Yardoc` for detailed API documentation.

## Error Handling

All parsing errors inherit from `SearchParser::ParseError`. Use the specific error classes for targeted handling of different error conditions.

## Compatibility

- Ruby 3.2+
- Compatible with Ruby 2.7+ with slight modifications

## Versioning

See `lib/search_parser/version.rb` for the current version.

## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/billdueber/search_parser.

## Links

- GitHub: https://github.com/billdueber/search_parser
- Documentation: See `docs/` directory for additional guides
- Query Language Cheat Sheet: See `docs/query_language_cheat_sheet.md`
- OpenSearch Query DSL: See `docs/opensearch_query_dsl.md`