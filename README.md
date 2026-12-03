# picorake

A task runner for PicoRuby that reads Rakefiles. The Rakefile is read at run time, so editing it needs no VM rebuild.

| Part | Contents | Runs on |
| --- | --- | --- |
| `mrbgems/picorake` | The core: DSL, tasks, prerequisite resolution, `plan` | mruby (picoruby), mruby/c (femtoruby) |
| `mrbgems/picorake-cli` | `Picorake::CLI`, the command line that `picorake` runs | mruby (picoruby), mruby/c (femtoruby) |
| `mrbgems/picorake-spawn` | `Picorake::Spawn`, which starts external commands from an argv without a shell | mruby on a POSIX host |
| `mrbgems/picorake-bin` | The `picorake` command and `sh`, with the three gems above | mruby on a POSIX host |
| `bin/r2p2-files` | Writes `/bin/picorake` for the R2P2 shell | R2P2-ESP32 on mruby |

## Writing a Rakefile

Write it as you would for rake.

```ruby
desc "Build build/app.txt"
task default: "build/app.txt"

file "build/app.txt" => ["src/app.txt"] do |t|
  sh "mkdir", "-p", "build"
  sh "cp", "src/app.txt", t.name
end

namespace :deploy do
  desc "Push to the given target"
  task :push, [:target] => "build/app.txt" do |t, args|
    puts "push to #{args[:target] || ENV['TARGET']}"
  end
end
```

- Supported: `task`, `file`, `namespace`, `desc`, `task default:`, tasks with arguments (`task :name, [:arg] => [:dep]`), `enhance`, `sh`, `ENV`, `require`
- Prerequisites run first, depth first, and each task runs at most once per run. A circular dependency stops the run with `Picorake::Error`
- An argument is passed to a prerequisite only when the prerequisite declares an argument with the same name
- A `file` task runs when its file is missing or when any prerequisite is newer than it. A prerequisite with no task is treated as an empty `file` task when its file exists
- Inside a `namespace`, prerequisites are looked up from the inner scope outward. `^` starts the lookup one scope out, and `rake:` starts it at the top level
- Load other Ruby files with an absolute path, such as `require "#{Dir.pwd}/lib/helper"`
- Not supported: `multitask` and `-j`, `rule`, `FileList`, `import`, `directory`, `clean`, automatic loading of `rakelib/`, searching parent directories for a Rakefile

## The picorake command

```text
picorake [-f FILE] [-T] [-n] [NAME=VALUE ...] [TASK[ARG,...] ...]
picorake -V
```

| Argument | Effect |
| --- | --- |
| none | Reads `Rakefile` in the current directory and runs `default` |
| `-V` | Prints the picorake commit and the PicoRuby commit the command was built from |
| `-f FILE` | Reads `FILE` as the Rakefile |
| `-T` | Lists the tasks that have a `desc` |
| `-n` | Prints the order tasks would run in, without running them |
| `NAME=VALUE` | Sets `ENV["NAME"]` to `VALUE` for the run |
| `TASK[ARG,...]` | Runs the task with arguments. Quote it in zsh |

When the Rakefile is missing or a task fails, picorake prints `picorake aborted!` and the reason to stderr and exits with status 1.

```console
$ picorake -T
picorake default              # Build build/app.txt
picorake deploy:push[target]  # Push to the given target
$ picorake "deploy:push[stg]"
mkdir -p build
cp src/app.txt build/app.txt
push to stg
$ picorake TARGET=prod deploy:push
push to prod
```

### Building

Install git, a C compiler and the CRuby version named by `.ruby-version`, using a version manager that reads `.ruby-version`, such as rbenv.

```console
$ git clone https://github.com/bash0C7/picorake.git
$ cd picorake
$ bin/picoruby-vm ensure
```

`bin/picoruby-vm ensure` fetches PicoRuby at the commit named by `SHA` in `bin/picoruby-vm` into `vendor/picoruby` and builds it with `build_config/host.rb`. Put the resulting `vendor/picoruby/build/host/bin/picorake` in a directory on your `PATH`.

## Running picorake from the R2P2 shell

picorake runs on R2P2-ESP32 boards that run the mruby VM (ESP32-S3). In your R2P2-ESP32 checkout, add `picorake-cli` to `components/picoruby-esp32/build_config/xtensa-esp-picoruby.rb`.

```ruby
conf.gem gemdir: "/path/to/picorake/mrbgems/picorake-cli"
```

Then, in the R2P2-ESP32 checkout, build and flash the firmware, write `/bin/picorake` with picorake's `bin/r2p2-files`, and send it to the board.

```console
$ rake picoruby:build
$ rake flash
$ /path/to/picorake/bin/r2p2-files out
$ rake "picomodem:put[out/bin/picorake,/bin/picorake]"
```

In the R2P2 shell, run `picorake` in the directory that holds the Rakefile.

```console
$> picorake -T
$> picorake deploy:push[stg]
```

The R2P2 shell has no `sh`. `file` tasks use the file system's modification times. The Rakefile is compiled on the board, and a Rakefile too large for the VM heap stops with `picorake aborted!` and `NoMemoryError`.

## Building picorake into your own VM

The PicoRuby commit and the CRuby version are chosen by your build, not by picorake. To check picorake on your PicoRuby commit, run its tests with `PICORUBY_SHA` (see Development).

Add `picorake-bin` to your PicoRuby build config to get the `picorake` command and `Picorake::Spawn`. It brings `picorake-cli`, `picorake-spawn` and `picorake` from the same picorake commit. Name that commit in `checksum_hash`.

```ruby
conf.gem github: "bash0C7/picorake", path: "mrbgems/picorake-bin", checksum_hash: "<picorake commit>"
```

From a picorake checkout in your project, such as `vendor/picorake`, use `gemdir`.

```ruby
conf.gem gemdir: File.expand_path("../vendor/picorake/mrbgems/picorake-bin", __dir__)
```

Gems of your own added to the same build config can be used from your Rakefile. picorake's `build_config/host.rb` is an example of a complete build config.

## Using picorake as a library in your app

The core gem alone lets an app define and run tasks.

```ruby
app = Picorake.application
Picorake.define_task(Picorake::Task, :build) { |t, args| puts t.name }
Picorake.define_task(Picorake::Task, :default => :build)

app.invoke("default")
app.lookup("build")   # => Picorake::Task
app.plan("default")   # => [task, args] pairs that need to run, in run order
```

| API | Behavior |
| --- | --- |
| `Picorake.application` | The `Picorake::Application` that holds the tasks |
| `Picorake.define_task(klass, *args, &block)` | Defines a task of class `klass`. `*args` takes the same forms as the DSL's `task` |
| `app.load(path)` | Reads a Rakefile. The DSL methods such as `task` are added to `Object` |
| `app.invoke(name, args_hash = {})` | Runs the task after its prerequisites |
| `app.plan(name, args_hash = {})` | Returns the steps that need to run, in run order, without running them |
| `app[name]`, `app.lookup(name)` | Returns the task. When there is none, `[]` raises `Picorake::Error` and `lookup` returns nil |
| `task.needed?(args)`, `task.execute(args)` | Checks and runs a single step |
| `Picorake.file_stamper = callable` | The timestamp source for `file` tasks. `callable.call(name)` returns epoch seconds or nil |

Running only the first step of `plan` moves the work forward one step at a time.

```ruby
stage, args = app.plan("summary", item_id: id).first
stage.execute(args) if stage
```

A subclass of `FileTask` that overrides `stamp` changes where that task's timestamp comes from.

```ruby
class RecordTask < Picorake::FileTask
  def stamp(args = nil)
    Store.updated_at(name)
  end
end
Picorake.define_task(RecordTask, "summary")
```

### mruby (picoruby)

Add the core gem to your build config.

```ruby
conf.gem gemdir: File.expand_path("../vendor/picorake/mrbgems/picorake", __dir__)
```

### mruby/c (femtoruby)

Add `picoruby-require` and `picoruby-time` to your build config.

```ruby
conf.gem core: "picoruby-require"
conf.gem core: "picoruby-time"
```

Put the Ruby files from `mrbgems/picorake/mrblib/` in a directory the VM can read, such as `/lib/picorake`, and `require` them in numeric order.

```ruby
root = "/lib/picorake"
%w(00_picorake 10_task_arguments 20_task 30_file_task 40_application 50_dsl).each do |name|
  require "#{root}/#{name}.rb"
end
```

On mruby/c:

- `private` is not enforced, so the DSL methods can be called from outside
- A task action inside a `namespace` block cannot read local variables from outside the `namespace` call. Use instance variables or constants
- There is no `lambda` or `proc`, so pass a `Proc.new` to `file_stamper`

## sh and Picorake::Spawn

`sh` and `Picorake::Spawn` start external commands without a shell. Commands are looked up on `PATH`.

`sh` takes the command and each argument as separate strings. It prints the command line to stderr, runs it, and raises `Picorake::Error` when the exit status is not 0. A single string that contains whitespace raises `ArgumentError`.

```ruby
sh "git", "fetch", "origin"
sh "make", chdir: "firmware", timeout_ms: 60_000
```

Use `Picorake::Spawn` to capture output.

```ruby
output, status = Picorake::Spawn.run(["git", "rev-parse", "HEAD"])
status = Picorake::Spawn.run(["make"], out: :inherit, err: :inherit)
output, statuses = Picorake::Spawn.pipeline([["git", "log", "--oneline"], ["head", "-n", "3"]])
output, status = Picorake::Spawn.run(["cat"], stdin_from: [[["printf", "%s", "a"]], [["date"]]])
```

| Option | Value |
| --- | --- |
| `stdin:` | A string written to the child's stdin. Without it, stdin is `/dev/null` |
| `stdin_from:` | An array of pipelines. Their outputs are joined in order and fed to the child's stdin. Cannot be used with `stdin:` |
| `out:` | `:capture` (default) returns `[output, status]`. `:inherit` writes to the parent's stdout and returns `status` |
| `err:` | `:merge` (default for `run`) goes where stdout goes, `:null` (default for `pipeline`) discards it, `:inherit` uses the parent's stderr |
| `chdir:` | The child's working directory |
| `timeout_ms:` | The children run in a process group of their own. When exceeded, that whole process group is stopped and `Picorake::Spawn::TimeoutError` is raised. Without `timeout_ms:`, the children stay in the caller's process group, so a Ctrl-C at the terminal reaches them too |

A command that cannot be started raises `Picorake::Spawn::Error`. When a `stdin_from:` pipeline fails, the child is not started and `Picorake::Spawn::FeedError` is raised. `FeedError` has `index` (which pipeline), `stage` (which stage in it) and `status`. `stage` is the first stage that exited non-zero, skipping stages killed by SIGPIPE (status 141), which die because a later stage stopped reading. When every failed stage was killed by SIGPIPE, `stage` is the first of them.

## Development

```console
$ bin/test
```

`bin/test` builds the VMs, then runs `test/core` and `test/cli` on both the mruby and mruby/c VMs and `test/host` on the mruby VM.

To run the tests on another PicoRuby commit, such as the one your own VM is built from, name it in `PICORUBY_SHA`. The VMs are built from that commit instead of the one named by `SHA` in `bin/picoruby-vm`.

```console
$ PICORUBY_SHA=<commit> bin/test
```

## License

MIT
