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
    Gem::Specification.expects(:find_by_name).with("ghost").at_least(0).raises(Gem::MissingSpecError.new("ghost", nil))

    assert_equal [[{ name: "root", version: "1.0", dependency: "target", requirement: ">= 0" }]],
                 GemWhy::Analyzer.new.find_dependency_chains("target")
  end

  private

  def stub_roots(*roots)
    Gem::Specification.expects(:each).multiple_yields(*roots).at_least(0)
    Gem::Specification.expects(:find_by_name).with("root").returns(roots.first).at_least(0)
  end
end
