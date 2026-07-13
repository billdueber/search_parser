# frozen_string_literal: true

require "spec_helper"

RSpec.describe "AST structural changes (Phrase < Term, AndNode < OrNode, Empty, printable_tree_structure)" do
  A = SearchParser::AST

  let(:term) { A::Term.new("hello") }
  let(:phrase) { A::Phrase.new("hello world") }
  let(:and_node) { A::AndNode.new(term, phrase) }
  let(:or_node) { A::OrNode.new(term, phrase) }
  let(:not_node) { A::NotNode.new(term) }
  let(:terms) { A::Terms.new([term, A::Term.new("world")]) }
  let(:multi) { A::MultiClause.new([and_node, or_node]) }
  let(:f_range) { A::FieldedRange.new("date", term, A::Term.new("2023")) }
  let(:f_in) { A::FieldedInequality.new("title", ">=", phrase) }
  let(:f) { A::Fielded.new("author", term) }
  let(:search) do
    s = A::Search.new("test")
    s.root = and_node
    s
  end

  # ---------------------------------------------------------------------------
  # Phrase < Term
  # ---------------------------------------------------------------------------

  describe "Phrase < Term" do
    it "inherits from Term" do
      expect(phrase).to be_a(A::Term)
    end

    it "reports its own node_type" do
      expect(phrase.node_type).to eq(:phrase)
    end

    it "is not is_type?(:term)" do
      expect(phrase.is_type?(:term)).to be(false)
    end

    it "is is_type?(:phrase)" do
      expect(phrase.is_type?(:phrase)).to be(true)
    end

    it "inherits value accessor from Term" do
      expect(phrase.value).to eq("hello world")
    end

    it "inherits deep_dup from Term, creating a Phrase" do
      duped = phrase.deep_dup
      expect(duped).to be_a(A::Phrase)
      expect(duped.value).to eq("hello world")
      expect(duped).to_not equal(phrase)
    end

    it "produces quoted to_s" do
      expect(phrase.to_s).to eq('"hello world"')
    end

    it "is not equal to a Term with the same value" do
      t = A::Term.new("hello world")
      expect(phrase).to_not eq(t)
    end

    it "is equal to another Phrase with the same value" do
      expect(phrase).to eq(A::Phrase.new("hello world"))
    end
  end

  # ---------------------------------------------------------------------------
  # AndNode < OrNode
  # ---------------------------------------------------------------------------

  describe "AndNode < OrNode" do
    it "inherits from OrNode" do
      expect(and_node).to be_a(A::OrNode)
    end

    it "reports its own node_type" do
      expect(and_node.node_type).to eq(:and)
    end

    it "is not is_type?(:or)" do
      expect(and_node.is_type?(:or)).to be(false)
    end

    it "is is_type?(:and)" do
      expect(and_node.is_type?(:and)).to be(true)
    end

    it "inherits children from OrNode" do
      expect(and_node.children).to eq([term, phrase])
    end

    it "inherits initialize from OrNode (sets parent)" do
      and_node # force creation first
      expect(term.parent).to equal(and_node)
      expect(phrase.parent).to equal(and_node)
    end

    it "inherits deep_dup from OrNode" do
      duped = and_node.deep_dup
      expect(duped).to be_a(A::AndNode)
      expect(duped).to_not equal(and_node)
      expect(duped.left.value).to eq("hello")
      expect(duped.right.value).to eq("hello world")
    end

    it "produces AND-style to_s" do
      expect(and_node.to_s).to eq('(hello AND "hello world")')
    end

    it "OrNode is not equal to AndNode with same children" do
      other = A::OrNode.new(term.deep_dup, phrase.deep_dup)
      expect(and_node).to_not eq(other)
    end

    it "AndNode is equal to another AndNode with same children" do
      expect(and_node).to eq(A::AndNode.new(A::Term.new("hello"), A::Phrase.new("hello world")))
    end
  end

  # ---------------------------------------------------------------------------
  # Empty node
  # ---------------------------------------------------------------------------

  describe "Empty node" do
    it "returns the same instance via .instance" do
      expect(A::Empty.instance).to equal(A::Empty.instance)
    end

    it "cannot be instantiated with .new" do
      expect { A::Empty.new }.to raise_error(NoMethodError, /private method/)
    end

    it "has node_type :empty" do
      expect(A::Empty.instance.node_type).to eq(:empty)
    end

    it "has to_s '<empty>'" do
      expect(A::Empty.instance.to_s).to eq("<empty>")
    end

    it "is equal to any Empty node (they are the same)" do
      expect(A::Empty.instance).to eq(A::Empty.instance)
    end

    it "is not equal to a non-Empty node" do
      expect(A::Empty.instance).to_not eq(term)
    end

    it "deep_dup returns self (singleton)" do
      empty = A::Empty.instance
      expect(empty.deep_dup).to equal(empty)
    end

    it "has no children" do
      expect(A::Empty.instance.children).to eq([])
    end

    it "has a printable_tree_structure string" do
      expect(A::Empty.instance.printable_tree_structure).to be_a(String)
    end
  end

  # ---------------------------------------------------------------------------
  # printable_tree_structure — leaf nodes return strings
  # ---------------------------------------------------------------------------

  describe "#printable_tree_structure" do
    it "Term returns a string" do
      expect(term.printable_tree_structure).to be_a(String)
      expect(term.printable_tree_structure).to include("hello")
    end

    it "Phrase returns a string" do
      expect(phrase.printable_tree_structure).to be_a(String)
      expect(phrase.printable_tree_structure).to include("hello world")
    end

    it "AndNode returns a hash with children arrays" do
      struct = and_node.printable_tree_structure
      expect(struct).to be_a(Hash)
      expect(struct.keys.first).to eq("AndNode")
      expect(struct.values.first).to be_a(Array)
      expect(struct.values.first.size).to eq(2)
    end

    it "OrNode returns a hash with children arrays" do
      struct = or_node.printable_tree_structure
      expect(struct).to be_a(Hash)
      expect(struct.keys.first).to eq("OrNode")
    end

    it "NotNode returns a hash" do
      struct = not_node.printable_tree_structure
      expect(struct).to be_a(Hash)
      expect(struct.keys.first).to eq("NotNode")
    end

    it "Terms returns a hash listing its children" do
      struct = terms.printable_tree_structure
      expect(struct).to be_a(Hash)
      expect(struct.keys.first).to eq("Terms")
      expect(struct.values.first.map { |s| s.class }.uniq).to eq([String])
    end

    it "MultiClause returns a hash" do
      struct = multi.printable_tree_structure
      expect(struct).to be_a(Hash)
      expect(struct.keys.first).to eq("MultiClause")
    end

    it "Fielded shows field name in the label" do
      struct = f.printable_tree_structure
      key = struct.keys.first
      expect(key).to include("author")
      expect(key).to include("<field>")
    end

    it "FieldedRange shows field name in the label" do
      struct = f_range.printable_tree_structure
      key = struct.keys.first
      expect(key).to include("date")
      expect(key).to include("<field>")
    end

    it "FieldedInequality shows field name in the label" do
      struct = f_in.printable_tree_structure
      key = struct.keys.first
      expect(key).to include("title")
      expect(key).to include("<field>")
    end

    it "Search returns a hash" do
      struct = search.printable_tree_structure
      expect(struct).to be_a(Hash)
      expect(struct.keys.first).to eq("Search")
    end
  end

  # ---------------------------------------------------------------------------
  # print_tree — smoke test (just verify it doesn't raise)
  # ---------------------------------------------------------------------------

  describe "#print_tree" do
    it "leaf nodes print without error" do
      expect { term.print_tree }.to output.to_stdout
    end

    it "composite nodes print without error" do
      expect { and_node.print_tree }.to output.to_stdout
    end
  end
end