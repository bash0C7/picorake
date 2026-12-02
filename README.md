# picorake

PicoRubyの上で動く、Rakefileの書式のtask runnerです。Rakefileは実行時に読むので、書き換えてもVMのbuildは要りません。

| 部品 | 中身 | 動くVM |
| --- | --- | --- |
| `mrbgems/picorake` | 芯。DSL、task、前提の解決、`plan` | mruby(picoruby)、mruby/c(femtoruby) |
| `mrbgems/picorake-spawn` | shellを通さずにargvから外のcommandを起こす`Picorake::Spawn` | mrubyのPOSIXのhost |
| `mrbgems/picorake-bin` | `picorake`コマンドと`sh` | mrubyのPOSIXのhost |
| `picorake.gembox` | 上の3つのgemと、それらが使うPicoRubyのgemの組 | mrubyのPOSIXのhost |

## Rakefileの書き方

rakeと同じ書式で書きます。

```ruby
desc "build/app.txtを作る"
task default: "build/app.txt"

file "build/app.txt" => ["src/app.txt"] do |t|
  sh "mkdir", "-p", "build"
  sh "cp", "src/app.txt", t.name
end

namespace :deploy do
  desc "指定した先へ送る"
  task :push, [:target] => "build/app.txt" do |t, args|
    puts "push to #{args[:target] || ENV['TARGET']}"
  end
end
```

- 書けるもの: `task`、`file`、`namespace`、`desc`、`task default:`、引数付きの`task :name, [:arg] => [:dep]`、`enhance`、`sh`、`ENV`、`require`
- 前提は深さ優先で先に走り、1回の実行で同じtaskは1度だけ走ります。循環していれば`Picorake::Error`で止まります
- 引数は、前提が同じ名前の引数を宣言しているときだけ前提へ渡ります
- `file`のtaskは、ファイルが無いか、前提のどれかが自分より新しいときに走ります。taskの無い前提でも、そのファイルがあれば中身の無い`file`のtaskとして扱います
- `namespace`の中の前提は、内側のscopeから外へ向かって探します。`^`で1段外から、`rake:`で最上位から探します
- 別のRubyのfileは、`require "#{Dir.pwd}/lib/helper"`のように絶対pathで読みます
- 持たないもの: `multitask`と`-j`、`rule`、`FileList`、`import`、`directory`、`clean`、`rakelib/`の自動の読み込み、上のdirectoryへのRakefileの探索

## picorakeコマンド

```text
picorake [-f FILE] [-T] [-n] [NAME=VALUE ...] [TASK[ARG,...] ...]
```

| 指定 | 動き |
| --- | --- |
| なし | cwdの`Rakefile`を読み、`default`を走らせる |
| `-f FILE` | `FILE`をRakefileとして読む |
| `-T` | `desc`の付いたtaskを一覧する |
| `-n` | 走らせずに、走る順だけを出す |
| `NAME=VALUE` | `ENV["NAME"]`に`VALUE`を入れる |
| `TASK[ARG,...]` | taskに引数を渡して走らせる。zshでは引用符で囲む |

Rakefileが無いときやtaskが失敗したときは、`picorake aborted!`と理由をstderrに出し、終了コード1で終わります。

```console
$ picorake -T
picorake default              # build/app.txtを作る
picorake deploy:push[target]  # 指定した先へ送る
$ picorake "deploy:push[stg]"
mkdir -p build
cp src/app.txt build/app.txt
push to stg
$ picorake TARGET=prod deploy:push
push to prod
```

### buildする

git、Cのcompiler、rbenvを用意し、`bin/picoruby-vm`の`CRUBY_VERSION`の版のCRubyを`rbenv install`で入れます。

```console
$ git clone https://github.com/bash0C7/picorake.git
$ cd picorake
$ bin/picoruby-vm ensure
```

`bin/picoruby-vm ensure`は、`bin/picoruby-vm`の`SHA`のcommitのPicoRubyを`vendor/picoruby`に取り、`build_config/host.rb`でbuildします。できた`vendor/picoruby/build/host/bin/picorake`を、`PATH`の通ったdirectoryに置きます。

## 自分のVMに焼き込む

picorakeを自分のprojectの`vendor/picorake`に置きます。

```console
$ git submodule add https://github.com/bash0C7/picorake.git vendor/picorake
```

PicoRubyのbuild構成に`picorake.gembox`を足すと、`picorake`コマンドと`Picorake::Spawn`が入ります。自分のgemを同じbuild構成に足すと、Rakefileからそのgemのclassを使えます。

```ruby
conf.gembox File.expand_path("../vendor/picorake/picorake", __dir__)
conf.gem gemdir: File.expand_path("../mrbgems/my-gem", __dir__)
```

PicoRubyのcommitは、picorakeの`bin/picoruby-vm`の`SHA`に合わせます。build構成の全体は、picorakeの`build_config/host.rb`が例です。

## アプリの中でライブラリとして使う

芯のgemだけで、アプリの中からtaskを定義し、走らせられます。

```ruby
app = Picorake.application
Picorake.define_task(Picorake::Task, :build) { |t, args| puts t.name }
Picorake.define_task(Picorake::Task, :default => :build)

app.invoke("default")
app.lookup("build")   # => Picorake::Task
app.plan("default")   # => 走る必要のある[task, args]を、走る順に並べた配列
```

| API | 動き |
| --- | --- |
| `Picorake.application` | taskを持つ`Picorake::Application` |
| `Picorake.define_task(klass, *args, &block)` | `klass`のtaskを定義する。`*args`はDSLの`task`と同じ形 |
| `app.load(path)` | Rakefileを読む。`task`などのDSLが`Object`に入る |
| `app.invoke(name, args_hash = {})` | 前提から順に走らせる |
| `app.plan(name, args_hash = {})` | 走らせずに、走る必要のある段を走る順に返す |
| `app[name]`、`app.lookup(name)` | taskを返す。無ければ`[]`は`Picorake::Error`を上げ、`lookup`はnilを返す |
| `task.needed?(args)`、`task.execute(args)` | 1段だけを判定し、走らせる |
| `Picorake.file_stamper = callable` | `file`のtaskの時刻。`callable.call(name)`がepoch秒かnilを返す |

`plan`の先頭の1段だけを`execute`すると、1段ずつ進められます。

```ruby
stage, args = app.plan("summary", item_id: id).first
stage.execute(args) if stage
```

`FileTask`の子classで`stamp`を上書きすると、そのtaskだけ時刻の取り方を変えられます。

```ruby
class RecordTask < Picorake::FileTask
  def stamp(args = nil)
    Store.updated_at(name)
  end
end
Picorake.define_task(RecordTask, "summary")
```

### mruby(picoruby)

build構成に芯のgemを足します。

```ruby
conf.gem gemdir: File.expand_path("../vendor/picorake/mrbgems/picorake", __dir__)
```

### mruby/c(femtoruby)

build構成に`picoruby-require`と`picoruby-time`を足します。

```ruby
conf.gem core: "picoruby-require"
conf.gem core: "picoruby-time"
```

`mrbgems/picorake/mrblib/`のRubyのfileを、VMが読めるfile system(R2P2ならflash)に置き、番号の順に`require`します。

```ruby
root = "/lib/picorake"
%w(00_picorake 10_task_arguments 20_task 30_file_task 40_application 50_dsl).each do |name|
  require "#{root}/#{name}.rb"
end
```

mruby/cでは次の点が違います。

- `private`が効かないので、DSLのmethodが外から呼べます
- `namespace`のblockの中のtaskの動作から、`namespace`の外のlocal変数は読めません。instance変数か定数を使います
- `lambda`と`proc`が無いので、`file_stamper`には`Proc.new`を渡します

## shとPicorake::Spawn

`sh`と`Picorake::Spawn`は、shellを通さずに外のcommandを起こします。commandは`PATH`から探します。

`sh`はcommandと引数を別々の文字列で受け取ります。command行をstderrに出してから走らせ、終了コードが0以外なら`Picorake::Error`を上げます。文字列を1つだけ渡し、その中に空白があれば`ArgumentError`です。

```ruby
sh "git", "fetch", "origin"
sh "make", chdir: "firmware", timeout_ms: 60_000
```

出力を取るときは`Picorake::Spawn`を使います。

```ruby
output, status = Picorake::Spawn.run(["git", "rev-parse", "HEAD"])
status = Picorake::Spawn.run(["make"], out: :inherit, err: :inherit)
output, statuses = Picorake::Spawn.pipeline([["git", "log", "--oneline"], ["head", "-n", "3"]])
output, status = Picorake::Spawn.run(["cat"], stdin_from: [[["printf", "%s", "a"]], [["date"]]])
```

| 引数 | 値 |
| --- | --- |
| `stdin:` | 子のstdinに渡す文字列。無ければ`/dev/null` |
| `stdin_from:` | pipelineの配列。各pipelineの出力を順につないで子のstdinに渡す。`stdin:`とは併用できない |
| `out:` | `:capture`(既定)なら`[output, status]`、`:inherit`なら親のstdoutに流して`status`を返す |
| `err:` | `:merge`(`run`の既定)はstdoutと同じ先、`:null`(`pipeline`の既定)は捨てる、`:inherit`は親のstderr |
| `chdir:` | 子のcwd |
| `timeout_ms:` | 超えると子のprocess groupごと止め、`Picorake::Spawn::TimeoutError`を上げる |

commandを起こせなければ`Picorake::Spawn::Error`を上げます。`stdin_from:`のpipelineが失敗すると子は起こさず、`Picorake::Spawn::FeedError`を上げます。`FeedError`は`index`(何番目のpipelineか)、`stage`(その中の何段目か)、`status`を持ちます。

## 開発

```console
$ bin/test
```

`bin/test`は、VMをbuildしてから、`test/core`をmrubyとmruby/cの両方のVMで、`test/host`をmrubyのVMで走らせます。

## License

MIT
