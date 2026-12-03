# frozen_string_literal: true

require_relative "dependent"

module GemWhy
  # Analyzes gem dependencies to find dependents and dependency chains
  class Analyzer
    def initialize
      @spec_cache = {}
    end

    # Finds all gems that directly depend on the target gem
    # @param target_gem_name [String] the gem to find dependents for
    # @return [Array<Dependent>] array of Dependent objects
    def find_direct_dependents(target_gem_name)
      Gem::Specification.flat_map do |spec|
        direct_dependents_for_spec(spec, target_gem_name)
      end.sort_by(&:name)
    end

    # Finds all dependency chains leading to the target gem
    # @param target_gem_name [String] the gem to find chains for
    # @return [Array<Array<Hash>>] array of dependency chains
    def find_dependency_chains(target_gem_name)
      chains = []
      normalized_target = target_gem_name.downcase

      Gem::Specification.each do |spec|
        paths = find_paths_to_target(spec, normalized_target, [])
        chains.concat(paths)
      end

      chains.uniq.sort_by { |chain| chain.first[:name] }
    end

    private

    # Recursively finds all paths from current gem to target gem
    # @param spec [Gem::Specification] the installed gem being explored
    # @param target_gem [String] the gem we're searching for
    # @param path [Array<Hash>] the current dependency path
    # @param visited [Set<String>] installed spec identities on this path
    # @return [Array<Array<Hash>>] array of paths to the target
    def find_paths_to_target(spec, target_gem, path, visited = Set.new)
      return [] if visited.include?(spec.full_name)

      collect_dependency_paths(spec, target_gem, path, visited.dup.add(spec.full_name))
    end

    def collect_dependency_paths(spec, target_gem, path, visited)
      paths = []

      spec.dependencies.each do |dep|
        new_node = build_dependency_node(spec, dep)
        paths.concat(process_dependency(dep, target_gem, path, new_node, visited))
      end

      paths
    end

    def process_dependency(dep, target_gem, path, new_node, visited)
      return [path + [new_node]] if dep.name.downcase == target_gem

      spec = load_gem_spec(dep)
      spec ? find_paths_to_target(spec, target_gem, path + [new_node], visited) : []
    end

    def load_gem_spec(dep)
      key = [dep.name, dep.requirement.to_s]
      @spec_cache.fetch(key) do
        @spec_cache[key] = Gem::Specification.find_by_name(dep.name, dep.requirement)
      rescue Gem::MissingSpecError
        @spec_cache[key] = nil
      end
    end

    def build_dependency_node(spec, dep)
      name = spec.name
      version = spec.version.to_s
      dependency = dep.name
      requirement = dep.requirement.to_s
      { name:, version:, dependency:, requirement: }
    end

    def direct_dependents_for_spec(spec, target_gem_name)
      spec.dependencies
          .filter { |dep| dep.name.downcase == target_gem_name.downcase }
          .map do |dep|
            Dependent.new(name: spec.name, version: spec.version.to_s, requirement: dep.requirement.to_s)
          end
    end
  end
end
