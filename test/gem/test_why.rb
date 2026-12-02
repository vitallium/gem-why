# frozen_string_literal: true

require "test_helper"
require "rubygems/commands/why_command"
require "stringio"
require "json"

module WhyCommandTestSupport
  private

  def stub_installed_gems
    alpha = Gem::Specification.new("alpha", "1.0") { |spec| spec.add_dependency("middle", ">= 2.0") }
    middle = Gem::Specification.new("middle", "2.0") { |spec| spec.add_development_dependency("target", "~> 3.0") }
    zeta = Gem::Specification.new("zeta", "1.0") { |spec| spec.add_dependency("TARGET", ">= 1.0") }
    stub_specs(zeta, middle, alpha)
  end

  def stub_specs(*specs)
    Gem::Specification.expects(:each).multiple_yields(*specs).at_least(0)
    specs.each { |spec| Gem::Specification.expects(:find_by_name).with(spec.name).returns(spec).at_least(0) }
    middle = specs.find { |spec| spec.name == "middle" }
    Gem::Specification.expects(:find_by_name).with("middle", Gem::Requirement.new(">= 2.0")).returns(middle).at_least(0)
  end

  def run_command(*args, tty: false)
    @output = StringIO.new
    @output.define_singleton_method(:tty?) { tty }
    ui = Gem::StreamUI.new(StringIO.new, @output, @output)
    Gem::DefaultUserInteraction.use_ui(ui) { Gem::Commands::WhyCommand.new.invoke(*args) }
    @output.string
  end
end

class TestWhyCommand < Minitest::Test
  include WhyCommandTestSupport

  def test_help_shows_how_to_call_the_command
    assert_includes run_command("--help"), "gem why GEMNAME [options]"
  end

  def test_command_requires_gem_name
    error = assert_raises(Gem::CommandLineError) { run_command }

    assert_includes error.message, "Please specify a gem name"
  end

  def test_version_flag_shows_version_without_a_gem_name
    assert_raises(Gem::SystemExitException) { run_command("--version") }

    assert_equal "gem-why version #{GemWhy::VERSION}\n", @output.string
  end

  def test_direct_mode_lists_only_immediate_dependents_in_order
    stub_installed_gems

    lines = run_command("-d", "TARGET").lines.map(&:strip).reject(&:empty?)

    assert_equal [
      "Gems that depend on target:",
      "middle (2.0) requires target ~> 3.0",
      "zeta (1.0) requires target >= 1.0",
      "Total: 2 gem(s)"
    ], lines
  end

  def test_direct_mode_reports_no_dependents
    stub_installed_gems

    assert_equal "No gems depend on unknown\n", run_command("--direct", "unknown")
  end

  def test_default_mode_explains_a_transitive_dependency
    stub_installed_gems

    output = run_command("target")

    assert_includes output, "alpha => middle => target"
    assert_includes output, "alpha (1.0) requires middle >= 2.0"
    assert_includes output, "middle (2.0) requires target ~> 3.0"
    assert_includes output, "Total: 3 root gem(s) depend on target"
    assert_includes output, "Found 3 dependency chain(s)"
  end

  def test_no_color_disables_ansi_codes_on_a_terminal
    previous_color_setting = Rainbow.enabled
    Rainbow.enabled = true
    stub_installed_gems

    assert_includes run_command("-d", "target", tty: true), "\e["
    refute_includes run_command("-d", "--no-color", "target", tty: true), "\e["
  ensure
    Rainbow.enabled = previous_color_setting
  end

  def test_direct_json_lists_immediate_dependents
    stub_installed_gems

    assert_equal({
                   "target" => "target", "mode" => "direct", "total" => 2,
                   "dependents" => [
                     { "name" => "middle", "version" => "2.0", "requirement" => "~> 3.0" },
                     { "name" => "zeta", "version" => "1.0", "requirement" => ">= 1.0" }
                   ]
                 }, JSON.parse(run_command("--json", "--direct", "target")))
  end

  def test_deep_json_reports_the_full_chain_and_counts
    stub_installed_gems

    data = JSON.parse(run_command("--json", "target"))
    assert_equal ["target", "deep", 3, 3], data.values_at("target", "mode", "root_gems", "total_chains")
    chain = data.fetch("chains").find { |path| path.first.fetch("name") == "alpha" }
    assert_equal [
      { "name" => "alpha", "version" => "1.0", "dependency" => "middle", "requirement" => ">= 2.0" },
      { "name" => "middle", "version" => "2.0", "dependency" => "target", "requirement" => "~> 3.0" }
    ], chain
  end
end

class TestWhyTree < Minitest::Test
  include WhyCommandTestSupport

  def test_tree_mode_draws_the_transitive_path
    stub_installed_gems

    assert_includes run_command("-t", "target"), <<~TREE
      alpha (1.0)
      └── middle >= 2.0
          └── middle (2.0) requires target ~> 3.0
              └── target ✓
    TREE
  end

  def test_tree_mode_draws_both_direct_and_transitive_paths
    stub_branching_root

    assert_includes run_command("--tree", "target"), <<~TREE
      alpha (1.0)
      ├── middle >= 2.0
      │   └── middle (2.0) requires target ~> 3.0
      │       └── target ✓
      └── target >= 4.0
          └── target ✓
    TREE
  end

  def test_tree_keeps_installed_root_versions_separate
    stub_versioned_roots

    output = run_command("--tree", "target")
    assert_includes output, "alpha (1.0)\n└── target >= 1.0"
    assert_includes output, "alpha (2.0)\n└── target ~> 2.0"
    assert_includes output, "Total: 2 root gem(s) depend on target"

    data = JSON.parse(run_command("--tree", "--json", "target"))
    assert_equal 2, data.fetch("total_roots")
    assert_equal [["alpha", "1.0", ">= 1.0"], ["alpha", "2.0", "~> 2.0"]], root_requirements(data)
  end

  def test_tree_json_nests_dependencies_under_their_root
    stub_installed_gems

    data = JSON.parse(run_command("--json", "--tree", "target"))
    assert_equal ["target", "tree", 3], data.values_at("target", "mode", "total_roots")
    root = data.fetch("roots").find { |entry| entry.fetch("name") == "alpha" }
    assert_equal "1.0", root.fetch("version")
    leaf = tree_node("middle", "2.0", "target", "~> 3.0")
    assert_equal [tree_node("alpha", "1.0", "middle", ">= 2.0", [leaf])], root.fetch("tree")
  end

  def test_tree_json_keeps_both_outgoing_edges_and_their_requirements
    stub_branching_root

    data = JSON.parse(run_command("--tree", "--json", "target"))
    root = data.fetch("roots").find { |entry| entry.fetch("name") == "alpha" }
    leaf = tree_node("middle", "2.0", "target", "~> 3.0")
    assert_equal [
      tree_node("alpha", "1.0", "middle", ">= 2.0", [leaf]),
      tree_node("alpha", "1.0", "target", ">= 4.0")
    ], root.fetch("tree")
  end

  private

  def tree_node(name, version, dependency, requirement, children = [])
    { "name" => name, "version" => version, "dependency" => dependency,
      "requirement" => requirement, "children" => children }
  end

  def stub_branching_root
    alpha = Gem::Specification.new("alpha", "1.0") do |spec|
      spec.add_dependency("middle", ">= 2.0")
      spec.add_dependency("target", ">= 4.0")
    end
    middle = Gem::Specification.new("middle", "2.0") { |spec| spec.add_development_dependency("target", "~> 3.0") }
    stub_specs(alpha, middle)
  end

  def stub_versioned_roots
    older = Gem::Specification.new("alpha", "1.0") { |spec| spec.add_dependency("target", ">= 1.0") }
    newer = Gem::Specification.new("alpha", "2.0") { |spec| spec.add_dependency("target", "~> 2.0") }
    Gem::Specification.expects(:each).multiple_yields(newer, older).at_least(0)
    Gem::Specification.expects(:find_by_name).with("alpha").returns(newer).at_least(0)
  end

  def root_requirements(data)
    data.fetch("roots").map do |root|
      [root.fetch("name"), root.fetch("version"), root.fetch("tree").first.fetch("requirement")]
    end.sort
  end
end
