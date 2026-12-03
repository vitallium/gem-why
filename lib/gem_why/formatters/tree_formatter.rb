# frozen_string_literal: true

require_relative "base_formatter"

module GemWhy
  module Formatters
    # Formats tree visualization output
    class TreeFormatter < BaseFormatter
      attr_reader :tree_builder

      def initialize(command, tree_builder)
        super(command)
        @tree_builder = tree_builder
      end

      # Formats and displays dependency tree
      # @param gem_name [String] the target gem name
      # @param chains [Array<Array<Hash>>] the dependency chains
      # @return [void]
      def format(gem_name, chains)
        return say "No gems depend on #{colorize(gem_name, :yellow)}" if chains.empty?

        say "Dependency tree for #{colorize(gem_name, :cyan)}:\n\n"
        chains_by_root = chains.group_by { |chain| chain.first.values_at(:name, :version) }
        chains_by_root.each do |(name, version), root_chains|
          print_root_tree(name, version, root_chains, gem_name)
        end
        say "#{colorize("Total:", :green)} #{chains_by_root.size} root gem(s) depend on #{gem_name}"
      end

      private

      def print_root_tree(name, version, root_chains, gem_name)
        say "#{colorize(name, :blue)} (#{version})"

        tree = tree_builder.build_tree_structure(root_chains)
        display_tree_node(tree, "", gem_name)

        say ""
      end

      def display_tree_node(tree, prefix, target_gem, depth = 0)
        return if tree.empty?

        tree.each_with_index do |node, index|
          is_last = index == tree.size - 1
          display_node_line(node, prefix, is_last, depth)
          display_children_or_target(node, prefix, is_last, target_gem, depth)
        end
      end

      def display_node_line(node, prefix, is_last, depth)
        connector = is_last ? "└──" : "├──"
        dependency = "#{node[:dependency]} #{node[:requirement]}"
        source = "#{node[:name]} (#{node[:version]}) requires " unless depth.zero?
        say "#{prefix}#{connector} #{source}#{dependency}"
      end

      def display_children_or_target(value, prefix, is_last, target_gem, depth)
        new_prefix = prefix + (is_last ? "    " : "│   ")

        if value[:children].empty?
          say "#{new_prefix}└── #{colorize(target_gem, :cyan)} #{colorize("✓", :green)}"
        else
          display_tree_node(value[:children], new_prefix, target_gem, depth + 1)
        end
      end
    end
  end
end
