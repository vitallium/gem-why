# frozen_string_literal: true

require "test_helper"
require "gem_why/analyzer"

class TestAnalyzer < Minitest::Test
  def test_chain_search_keeps_one_copy_of_repeated_paths
    root = Gem::Specification.new("root", "1.0") { |spec| spec.add_dependency("target", ">= 2.0") }
    stub_roots(root, root)

    assert_equal [[{ name: "root", version: "1.0", dependency: "target", requirement: ">= 2.0" }]],
                 GemWhy::Analyzer.new.find_dependency_chains("TARGET")
  end

  def test_chain_search_skips_cycles_and_missing_specs
    root = Gem::Specification.new("root", "1.0") do |spec|
      spec.add_dependency("root")
      spec.add_dependency("ghost")
      spec.add_dependency("target")
    end
    stub_roots(root)
    Gem::Specification.expects(:find_by_name).with("root", Gem::Requirement.default).returns(root)
    stub_missing_spec("ghost")

    assert_equal [[{ name: "root", version: "1.0", dependency: "target", requirement: ">= 0" }]],
                 GemWhy::Analyzer.new.find_dependency_chains("target")
  end

  def test_chain_search_follows_only_a_compatible_version
    stub_versioned_middle
    stub_missing_spec("wanted")
    stub_missing_spec("unwanted")

    analyzer = GemWhy::Analyzer.new
    assert_equal [[
      { name: "root", version: "1.0", dependency: "middle", requirement: "~> 1.0" },
      { name: "middle", version: "1.0", dependency: "wanted", requirement: ">= 0" }
    ]], root_paths(analyzer, "wanted")
    assert_empty root_paths(analyzer, "unwanted")
  end

  private

  def root_paths(analyzer, target)
    analyzer.find_dependency_chains(target).select { |chain| chain.first[:name] == "root" }
  end

  def stub_versioned_middle
    root = Gem::Specification.new("root", "1.0") { |spec| spec.add_dependency("middle", "~> 1.0") }
    compatible = Gem::Specification.new("middle", "1.0") { |spec| spec.add_dependency("wanted") }
    incompatible = Gem::Specification.new("middle", "2.0") { |spec| spec.add_dependency("unwanted") }
    stub_roots(root, incompatible, compatible)
    Gem::Specification.expects(:find_by_name).with("middle", Gem::Requirement.new("~> 1.0"))
                      .returns(compatible).at_least(0)
  end

  def stub_missing_spec(name)
    [[], [Gem::Requirement.default]].each do |requirements|
      Gem::Specification.expects(:find_by_name).with(name, *requirements).at_least(0)
                        .raises(Gem::MissingSpecError.new(name, nil))
    end
  end

  def stub_roots(*roots)
    Gem::Specification.expects(:each).multiple_yields(*roots).at_least(0)
    roots.uniq(&:name).each do |spec|
      Gem::Specification.expects(:find_by_name).with(spec.name).returns(spec).at_least(0)
    end
  end
end
