# frozen_string_literal: true

require_relative "../search_parser_spec_support"

# Helpers — short aliases for node constructors used throughout
module NodeHelpers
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
end

RSpec.describe "AST traversal — children, descendants, flatten" do
  include NodeHelpers

  # ------------------------------------------------------------------
  # children
  # ------------------------------------------------------------------
  describe "#children" do
    context "leaf nodes" do
      it "Term returns []" do
        expect(term("cat").children).to eq([])
      end

      it "Phrase returns []" do
        expect(phrase("hello world").children).to eq([])
      end
    end

    context "Terms" do
      it "returns its term array" do
        a = term("a")
        b = term("b")
        t = SearchParser::AST::Terms.new([a, b])
        expect(t.children).to eq([a, b])
      end
    end

    context "AndNode" do
      it "returns [left, right]" do
        l = term("a")
        r = term("b")
        node = and_node(l, r)
        expect(node.children).to eq([l, r])
      end
    end

    context "OrNode" do
      it "returns [left, right]" do
        l = term("a")
        r = term("b")
        node = or_node(l, r)
        expect(node.children).to eq([l, r])
      end
    end

    context "NotNode" do
      it "returns [operand]" do
        op = term("a")
        node = not_node(op)
        expect(node.children).to eq([op])
      end
    end

    context "Fielded" do
      it "returns [value]" do
        v = terms("cat")
        node = fielded("title", v)
        expect(node.children).to eq([v])
      end
    end

    context "FieldedRange" do
      it "returns [lower, upper]" do
        lo = term("2000")
        hi = term("2020")
        node = fielded_range("date", lo, hi)
        expect(node.children).to eq([lo, hi])
      end
    end

    context "FieldedInequality" do
      it "returns [value]" do
        v = term("2010")
        node = fielded_inequality("date", ">=", v)
        expect(node.children).to eq([v])
      end
    end

    context "MultiClause" do
      it "returns the clause array" do
        a = term("a")
        b = term("b")
        node = multi_clause(a, b)
        expect(node.children).to eq([a, b])
      end
    end

    context "Search" do
      it "returns [root] when root is set" do
        s = SearchParser::AST::Search.new("cat")
        r = term("cat")
        s.root = r
        expect(s.children).to eq([r])
      end

      it "returns [] when root is nil" do
        s = SearchParser::AST::Search.new("cat")
        expect(s.children).to eq([])
      end
    end
  end

  # ------------------------------------------------------------------
  # parent links (set by constructors)
  # ------------------------------------------------------------------
  describe "parent links set by constructors" do
    it "AndNode sets parent on both children" do
      l = term("a")
      r = term("b")
      node = and_node(l, r)
      expect(l.parent).to be(node)
      expect(r.parent).to be(node)
    end

    it "OrNode sets parent on both children" do
      l = term("a")
      r = term("b")
      node = or_node(l, r)
      expect(l.parent).to be(node)
      expect(r.parent).to be(node)
    end

    it "NotNode sets parent on operand" do
      op = term("a")
      node = not_node(op)
      expect(op.parent).to be(node)
    end

    it "Fielded sets parent on value" do
      v = terms("cat")
      node = fielded("title", v)
      expect(v.parent).to be(node)
    end

    it "FieldedRange sets parent on lower and upper" do
      lo = term("2000")
      hi = term("2020")
      node = fielded_range("date", lo, hi)
      expect(lo.parent).to be(node)
      expect(hi.parent).to be(node)
    end

    it "FieldedInequality sets parent on value" do
      v = term("2010")
      node = fielded_inequality("date", ">=", v)
      expect(v.parent).to be(node)
    end

    it "MultiClause sets parent on every clause" do
      a = term("a")
      b = term("b")
      node = multi_clause(a, b)
      expect(a.parent).to be(node)
      expect(b.parent).to be(node)
    end

    it "Terms sets parent on every term child" do
      a = term("a")
      b = term("b")
      t = SearchParser::AST::Terms.new([a, b])
      expect(a.parent).to be(t)
      expect(b.parent).to be(t)
    end

    it "Search sets parent on root" do
      s = SearchParser::AST::Search.new("cat")
      r = term("cat")
      s.root = r
      expect(r.parent).to be(s)
    end

    it "leaf nodes begin with parent nil" do
      expect(term("a").parent).to be_nil
      expect(phrase("hello").parent).to be_nil
    end
  end

  # ------------------------------------------------------------------
  # descendants
  # ------------------------------------------------------------------
  describe "#descendants" do
    it "returns [] for a leaf Term" do
      expect(term("a").descendants).to eq([])
    end

    it "returns [] for a leaf Phrase" do
      expect(phrase("a b").descendants).to eq([])
    end

    it "returns immediate children for a flat AndNode with leaf children" do
      l = term("a")
      r = term("b")
      node = and_node(l, r)
      # l and r are themselves leaves, so descendants == children
      expect(node.descendants).to eq([l, r])
    end

    it "returns all nodes below self in depth-first order for a nested tree" do
      # (a AND b) OR c
      #   OrNode
      #   ├─ AndNode
      #   │   ├─ Term a
      #   │   └─ Term b
      #   └─ Term c
      a = term("a")
      b = term("b")
      c = term("c")
      an = and_node(a, b)
      on = or_node(an, c)

      # descendants of OrNode (excludes self):
      #   AndNode, Term(a), Term(b), Term(c)
      expect(on.descendants).to eq([an, a, b, c])
    end

    it "returns all children for a MultiClause with leaf clauses" do
      a = term("a")
      b = term("b")
      node = multi_clause(a, b)
      expect(node.descendants).to eq([a, b])
    end

    it "includes Terms' term children when Terms is a descendant" do
      ta = term("a")
      tb = term("b")
      t = SearchParser::AST::Terms.new([ta, tb])
      node = not_node(t)
      # descendants of NotNode: Terms, Term(a), Term(b)
      expect(node.descendants).to eq([t, ta, tb])
    end
  end

  # ------------------------------------------------------------------
  # flatten
  # ------------------------------------------------------------------
  describe "#flatten" do
    it "returns [self] for a leaf Term" do
      t = term("a")
      expect(t.flatten).to eq([t])
    end

    it "returns [self] for a leaf Phrase" do
      p = phrase("hello world")
      expect(p.flatten).to eq([p])
    end

    it "returns self + descendants for AndNode" do
      l = term("a")
      r = term("b")
      node = and_node(l, r)
      expect(node.flatten).to eq([node, l, r])
    end

    it "includes all nodes in a deeper tree (depth-first, self first)" do
      # (a AND b) OR c
      a = term("a")
      b = term("b")
      c = term("c")
      an = and_node(a, b)
      on = or_node(an, c)

      expect(on.flatten).to eq([on, an, a, b, c])
    end

    it "does not mutate the tree (flatten called twice returns same sequence)" do
      a = term("a")
      b = term("b")
      node = and_node(a, b)
      first  = node.flatten
      second = node.flatten
      expect(first).to eq(second)
    end

    it "works on a Search wrapping a deeper tree" do
      a = term("a")
      b = term("b")
      an = and_node(a, b)
      s = SearchParser::AST::Search.new("a AND b")
      s.root = an
      expect(s.flatten).to eq([s, an, a, b])
    end
  end
end
