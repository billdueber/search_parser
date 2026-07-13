# frozen_string_literal: true

require_relative "../../search_parser_spec_support"

module DeepDupHelpers
  A = SearchParser::AST

  def term(v) = A::Term.new(v)
  def phrase(v) = A::Phrase.new(v)
  def terms(*vs) = A::Terms.new(vs.map { |v| term(v) })
  def and_node(l, r) = A::AndNode.new(l, r)
  def or_node(l, r) = A::OrNode.new(l, r)
  def not_node(op) = A::NotNode.new(op)
  def fielded(f, v) = A::Fielded.new(f, v)
  def fielded_range(f, lo, hi) = A::FieldedRange.new(f, lo, hi)
  def fielded_inequality(f, op, v) = A::FieldedInequality.new(f, op, v)
  def multi_clause(*nodes) = A::MultiClause.new(nodes)
  def search(raw, root = nil)
    s = A::Search.new(raw)
    s.root = root if root
    s
  end
end

RSpec.describe "AST#deep_dup" do
  include DeepDupHelpers

  # ------------------------------------------------------------------
  # Leaf nodes — Term and Phrase
  # ------------------------------------------------------------------
  describe "Term#deep_dup" do
    it "returns an equal node" do
      t = term("cat")
      expect(t.deep_dup).to eq(t)
    end

    it "returns a new object" do
      t = term("cat")
      expect(t.deep_dup).not_to be(t)
    end

    it "preserves the value" do
      expect(term("cat").deep_dup.value).to eq("cat")
    end

    it "calls the block with the new node and returns the block's result" do
      t = term("cat")
      seen = []
      result = t.deep_dup { |n| seen << n; n }
      expect(seen).to eq([result])
    end
  end

  describe "Phrase#deep_dup" do
    it "returns an equal node" do
      p = phrase("hello world")
      expect(p.deep_dup).to eq(p)
    end

    it "returns a new object" do
      p = phrase("hello world")
      expect(p.deep_dup).not_to be(p)
    end

    it "preserves the value" do
      expect(phrase("hello world").deep_dup.value).to eq("hello world")
    end
  end

  # ------------------------------------------------------------------
  # Terms (container of leaves)
  # ------------------------------------------------------------------
  describe "Terms#deep_dup" do
    subject(:original) { terms("a", "b") }

    it "returns an equal node" do
      expect(original.deep_dup).to eq(original)
    end

    it "returns a new Terms object" do
      expect(original.deep_dup).not_to be(original)
    end

    it "produces new child Term objects" do
      dup = original.deep_dup
      original.terms.each_with_index do |orig_term, i|
        expect(dup.terms[i]).not_to be(orig_term)
      end
    end

    it "sets parent of each duped child to the new Terms node" do
      dup = original.deep_dup
      dup.terms.each { |t| expect(t.parent).to be(dup) }
    end

    it "yields every node (children before parent) to the block" do
      seen = []
      original.deep_dup { |n| seen << n.node_type; n }
      expect(seen.count(:term)).to eq(2)
      expect(seen.last).to eq(:terms)
    end
  end

  # ------------------------------------------------------------------
  # Binary nodes — AndNode and OrNode
  # ------------------------------------------------------------------
  [:and, :or].each do |op|
    describe "#{op.upcase} node #deep_dup" do
      subject(:original) do
        op == :and ? and_node(term("a"), term("b")) : or_node(term("a"), term("b"))
      end

      it "returns an equal node" do
        expect(original.deep_dup).to eq(original)
      end

      it "returns a new object" do
        expect(original.deep_dup).not_to be(original)
      end

      it "produces a new left child" do
        expect(original.deep_dup.left).not_to be(original.left)
      end

      it "produces a new right child" do
        expect(original.deep_dup.right).not_to be(original.right)
      end

      it "sets parent of duped children to the new node" do
        dup = original.deep_dup
        expect(dup.left.parent).to be(dup)
        expect(dup.right.parent).to be(dup)
      end

      it "calls block on every node post-order" do
        seen = []
        original.deep_dup { |n| seen << n.node_type; n }
        expect(seen.first(2)).to match_array(%i[term term])
        expect(seen.last).to eq(op)
      end
    end
  end

  # ------------------------------------------------------------------
  # NotNode (unary)
  # ------------------------------------------------------------------
  describe "NotNode#deep_dup" do
    subject(:original) { not_node(term("spam")) }

    it "returns an equal node" do
      expect(original.deep_dup).to eq(original)
    end

    it "returns a new object" do
      expect(original.deep_dup).not_to be(original)
    end

    it "produces a new operand" do
      expect(original.deep_dup.operand).not_to be(original.operand)
    end

    it "sets parent of duped operand to the new node" do
      dup = original.deep_dup
      expect(dup.operand.parent).to be(dup)
    end
  end

  # ------------------------------------------------------------------
  # Fielded
  # ------------------------------------------------------------------
  describe "Fielded#deep_dup" do
    subject(:original) { fielded("title", term("cats")) }

    it "returns an equal node" do
      expect(original.deep_dup).to eq(original)
    end

    it "returns a new object" do
      expect(original.deep_dup).not_to be(original)
    end

    it "preserves the field name" do
      expect(original.deep_dup.field).to eq("title")
    end

    it "produces a new value node" do
      expect(original.deep_dup.value).not_to be(original.value)
    end

    it "sets parent of duped value to the new node" do
      dup = original.deep_dup
      expect(dup.value.parent).to be(dup)
    end
  end

  # ------------------------------------------------------------------
  # FieldedRange
  # ------------------------------------------------------------------
  describe "FieldedRange#deep_dup" do
    subject(:original) { fielded_range("date", term("2000"), term("2020")) }

    it "returns an equal node" do
      expect(original.deep_dup).to eq(original)
    end

    it "returns a new object" do
      expect(original.deep_dup).not_to be(original)
    end

    it "produces a new lower node" do
      expect(original.deep_dup.lower).not_to be(original.lower)
    end

    it "produces a new upper node" do
      expect(original.deep_dup.upper).not_to be(original.upper)
    end

    it "sets parent of duped bounds to the new node" do
      dup = original.deep_dup
      expect(dup.lower.parent).to be(dup)
      expect(dup.upper.parent).to be(dup)
    end
  end

  # ------------------------------------------------------------------
  # FieldedInequality
  # ------------------------------------------------------------------
  describe "FieldedInequality#deep_dup" do
    subject(:original) { fielded_inequality("date", ">=", term("2010")) }

    it "returns an equal node" do
      expect(original.deep_dup).to eq(original)
    end

    it "returns a new object" do
      expect(original.deep_dup).not_to be(original)
    end

    it "preserves the operator string" do
      expect(original.deep_dup.operator).to eq(">=")
    end

    it "produces a new value node" do
      expect(original.deep_dup.value).not_to be(original.value)
    end

    it "sets parent of duped value to the new node" do
      dup = original.deep_dup
      expect(dup.value.parent).to be(dup)
    end
  end

  # ------------------------------------------------------------------
  # MultiClause
  # ------------------------------------------------------------------
  describe "MultiClause#deep_dup" do
    subject(:original) { multi_clause(term("a"), term("b"), term("c")) }

    it "returns an equal node" do
      expect(original.deep_dup).to eq(original)
    end

    it "returns a new object" do
      expect(original.deep_dup).not_to be(original)
    end

    it "produces all-new clause objects" do
      dup = original.deep_dup
      original.clauses.each_with_index do |orig_clause, i|
        expect(dup.clauses[i]).not_to be(orig_clause)
      end
    end

    it "sets parent of every duped clause to the new node" do
      dup = original.deep_dup
      dup.clauses.each { |c| expect(c.parent).to be(dup) }
    end
  end

  # ------------------------------------------------------------------
  # Search
  # ------------------------------------------------------------------
  describe "Search#deep_dup" do
    it "returns an equal node" do
      s = search("cat AND dog", and_node(term("cat"), term("dog")))
      expect(s.deep_dup).to eq(s)
    end

    it "returns a new object" do
      s = search("cat", term("cat"))
      expect(s.deep_dup).not_to be(s)
    end

    it "preserves raw_input" do
      s = search("cat", term("cat"))
      expect(s.deep_dup.raw_input).to eq("cat")
    end

    it "produces a new root node" do
      s = search("cat", term("cat"))
      expect(s.deep_dup.root).not_to be(s.root)
    end

    it "sets parent of the duped root to the new Search node" do
      s = search("cat", term("cat"))
      dup = s.deep_dup
      expect(dup.root.parent).to be(dup)
    end

    it "handles a nil root without raising" do
      s = SearchParser::AST::Search.new("cat")
      dup = s.deep_dup
      expect(dup.root).to be_nil
      expect(dup.raw_input).to eq("cat")
    end
  end

  # ------------------------------------------------------------------
  # Block called post-order on every node in a deep tree
  # ------------------------------------------------------------------
  describe "block post-order traversal" do
    it "visits every node in a nested tree exactly once" do
      # NOT (title:(a AND b))
      tree = not_node(fielded("title", and_node(term("a"), term("b"))))
      seen_types = []
      tree.deep_dup { |n| seen_types << n.node_type; n }
      expect(seen_types).to eq(%i[term term and fielded not])
    end

    it "can replace nodes via the block (e.g. swapping term values)" do
      original = and_node(term("a"), term("b"))
      dup = original.deep_dup do |n|
        if n.node_type == :term
          SearchParser::AST::Term.new(n.value.upcase)
        else
          n
        end
      end
      expect(dup.left.value).to eq("A")
      expect(dup.right.value).to eq("B")
    end
  end

  # ------------------------------------------------------------------
  # Base Node raises NotImplementedError
  # ------------------------------------------------------------------
  describe "Node base class" do
    it "raises NotImplementedError if deep_dup is not overridden" do
      stub_class = Class.new(SearchParser::AST::Node) do
        def node_type = :stub
        def to_s = "stub"
      end
      expect { stub_class.new.deep_dup }.to raise_error(NotImplementedError)
    end
  end
end
