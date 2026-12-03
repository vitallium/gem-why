# frozen_string_literal: true

module GemWhy
  # Builds tree structures from dependency chains
  class TreeBuilder
    # Builds a tree structure from dependency chains
    # @param chains [Array<Array<Hash>>] the dependency chains
    # @return [Array<Hash>] hierarchical tree structure
    def build_tree_structure(chains)
      tree = {}

      chains.each do |chain|
        chain.reduce(tree) { |level, edge| level[edge] ||= {} }
      end

      tree_nodes(tree)
    end

    private

    def tree_nodes(tree)
      tree.map { |edge, children| edge.merge(children: tree_nodes(children)) }
    end
  end
end
