class CliRunTest < Picotest::Test
  def setup
    @original = Picorake.application
    stamp = Time.now.to_i
    @path = "/tmp/picorake_cli_run_test_#{stamp}.rb"
    @target = "/tmp/picorake_cli_run_test_#{stamp}.out"
    @source = "/tmp/picorake_cli_run_test_#{stamp}.src"
    $picorake_log = []
  end

  def teardown
    [@path, @target, @source].each { |path| File.delete(path) if File.exist?(path) }
    ENV.delete("PICORAKE_CLI_RUN_TEST")
    Picorake.application = @original
  end

  def write(path, text)
    File.open(path, "w") { |f| f.puts text }
  end

  def test_second_run_in_the_same_vm_runs_each_action_once
    write(@path, "task :default do\n  $picorake_log << 'run'\nend")
    assert_equal(0, Picorake::CLI.run(["-f", @path]))
    assert_equal(0, Picorake::CLI.run(["-f", @path]))
    assert_equal(["run", "run"], $picorake_log)
  end

  def test_env_assignment_is_removed_after_the_run
    write(@path, "task :default do\n  $picorake_log << ENV['PICORAKE_CLI_RUN_TEST']\nend")
    assert_equal(0, Picorake::CLI.run(["-f", @path, "PICORAKE_CLI_RUN_TEST=set"]))
    assert_equal(["set"], $picorake_log)
    assert_equal(nil, ENV["PICORAKE_CLI_RUN_TEST"])
  end

  def test_env_assignment_restores_the_previous_value
    ENV["PICORAKE_CLI_RUN_TEST"] = "before"
    write(@path, "task :default do\n  $picorake_log << ENV['PICORAKE_CLI_RUN_TEST']\nend")
    assert_equal(0, Picorake::CLI.run(["-f", @path, "PICORAKE_CLI_RUN_TEST=during"]))
    assert_equal(["during"], $picorake_log)
    assert_equal("before", ENV["PICORAKE_CLI_RUN_TEST"])
  end

  def test_task_arguments_reach_the_action
    write(@path, "task :push, [:target] do |t, args|\n  $picorake_log << args[:target]\nend")
    assert_equal(0, Picorake::CLI.run(["-f", @path, "push[stg]"]))
    assert_equal(["stg"], $picorake_log)
  end

  def test_file_task_is_skipped_when_the_target_is_newer
    write(@source, "src")
    write(@path, "file '#{@target}' => '#{@source}' do |t|\n  File.open(t.name, 'w') { |f| f.puts 'out' }\n  $picorake_log << 'built'\nend")
    assert_equal(0, Picorake::CLI.run(["-f", @path, @target]))
    assert_equal(0, Picorake::CLI.run(["-f", @path, @target]))
    assert_equal(["built"], $picorake_log)
  end

  def test_failing_task_returns_one
    write(@path, "task :default do\n  raise 'boom'\nend")
    assert_equal(1, Picorake::CLI.run(["-f", @path]))
  end

  def test_unknown_task_returns_one
    write(@path, "task :default")
    assert_equal(1, Picorake::CLI.run(["-f", @path, "nothing"]))
  end

  def test_invalid_option_returns_one
    assert_equal(1, Picorake::CLI.run(["-x"]))
  end
end
