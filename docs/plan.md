# picorake計画

## 何を作るか

PicoRubyの上で動く、Rakefileの書式のtask定義と前提の解決。mrbgemとして作り、PicoRubyのVMに焼き込んで使う。芯はmruby(picoruby)とmruby/c(femtoruby)の両方で動き、mruby/cでは芯のRubyのfileを`require`で読む。

- `task`・`file`・`namespace`・`desc`・引数・`sh`・`ENV`を、rakeと同じ書き方と同じ意味で書ける
- 「作る必要があるか」の判定を、taskのclassで差し替えられる
- 今すぐ1つのprocessで走らせる走り手と、`picorake`のCLIを持つ
- 外の走り手(job queueなど)が、1回に1段ずつ進められる

## なぜ欲しいか

1. 途中から再開できるRakefile。rakeの「無い物、古い物だけ作る」を、job queueの上で1段ずつ、別のprocessや別の日に進められる。落ちた段だけをやり直せる。書式は、Rubyistが一番よく知っているRakefileのまま
2. Rubyを入れずに動くRakefile。CRubyとrbenv、bundlerの組み合わせで起きる失敗(版の取り違え、shimの呼び合い、足りないgem)が、道具の作業から無くなる。CRubyはVMを焼く所だけに残る
3. PicoRubyの動く所なら、同じRakefileが読める。Mac、Linux、マイコン(R2P2)、ブラウザ

## rakeとの関係

同じもの:

- 書式: `task`、`file`、`namespace`、`desc`、`task default:`、引数付きの`task :name, [:arg] => [:dep]`、`enhance`
- 前提の解決: 前提を先に深さ優先で走らせ、1回の実行で同じtaskは1度だけ走らせ、循環していれば止める
- 引数: 前提が同じ名前の引数を宣言しているときだけ、その値を前提へ渡す
- `file`の判定: ファイルが無いか、前提のどれかが自分より新しいときに作る。普通の`task`の時刻は常に「今」。taskの無い前提でも、そのファイルがあれば中身の無い`file`のtaskとして扱う
- CLI: `-f`、`-T`、`-n`、`NAME=VALUE`、失敗したら0以外の終了コード。`sh`は失敗したら例外

違うもの:

| 違い | 理由 |
| --- | --- |
| 並列(`multitask`、`-j`)を持たない | 今すぐ走らせる走り手を単純に保つ。並列は外の走り手(複数のworker)に任せる |
| DSLを`Object`にprivateで`include`する | `load`で読んだfileの最上位のselfが、呼んだ側のselfと別のobjectになり、`extend`では届かない |
| Rakefileが使えるgemは、VMに焼いたものだけ | PicoRubyに、実行時にgemを入れる仕組みが無い。純Rubyのfileは、翻訳器のある所なら実行時に`require`できる |
| CLIは`load`のために相対pathをcwd基準の絶対pathに直す | PicoRubyの`load`は相対pathを`$LOAD_PATH`から探す |
| `FileList`、`rule`、`import`、`directory`、`clean`、`rakelib/`の自動の読み込み、上のdirectoryへのRakefileの探索を持たない | 最初の約束を小さく保つ。要るものが出たら足す |

## 使い方

### CLI

```text
picorake [-f FILE] [-T] [-n] [NAME=VALUE ...] [TASK[ARG,...] ...]
```

- `-f`はRakefileのpath。既定はcwdの`Rakefile`
- `-T`は`desc`の付いたtaskの一覧、`-n`は走らせずに走る順だけを出す
- `NAME=VALUE`は`ENV`に入る

### ライブラリ

```ruby
app = Picorake.application
app.load("Rakefile")
app.lookup("summary")                       # => Picorake::Task
app.plan("summary", item_id: id)            # => 作る必要のあるtaskを、走る順に並べた配列
task.needed?(args)
task.execute(args)
```

### 引数とitem

rakeの引数の渡り方のまま、itemを指す。新しい書式は足さない。

```ruby
file "page_text", [:item_id] do |t, args|
end

file "summary", [:item_id] => "page_text" do |t, args|
end
```

## Rakefileを誰がどう読むか

読めるかどうかは、VMにRubyの翻訳器と、textを取る手段があるかで決まる。

| 場所 | 読み方 |
| --- | --- |
| Mac、Linux | VMが実行時に`load`で読む |
| R2P2(マイコン) | mrubyのfirmwareに焼いたCLIを、shellの1行の`/bin/picorake`が起こし、flashのRakefileを`load`で読む。外のcommandを起こす手段が無いので`sh`は使えない |
| ブラウザ | HTTPで取ったtextを`eval`する |
| 翻訳器を焼いていないVM(例: Cloudflare Worker) | buildでRakefileごと焼き込む。最上位はVMの初期化で走るので、最上位には宣言だけを書く |

## 判定

| taskのclass | 「作る必要があるか」 | 時刻の取り方 |
| --- | --- | --- |
| `Task` | 常に作る | 今 |
| `FileTask` | 無いか、前提の方が新しい | `Picorake.file_stamper`が返す値。CLIは`File::Stat`の更新時刻(epoch秒)を置く(hostでは`mruby-file-stat`を焼く)。置かなければnil |
| 使う側が足すclass | `FileTask`と同じ決まり | 使う側が決める(例: DBに置いた時刻) |

## jobとして走らせる

rakeと同じく、目標から前提を辿る。1回のclaimで1段だけ進める。

1. 外の走り手は、目標のtaskの名前と引数でjobを作る
2. claimした側が`plan(目標, 引数)`を出し、先頭の1段だけ`execute`する
3. 段が残っていれば、次の段の名前を添えてjobを戻す。残っていなければ完了にする

- 段の間の受け渡しは、作った物だけに限る。メモリ上の値は次の段へ渡らない
- 作り直すときは、その段の作った物を消してjobを戻す。後ろの段は時刻の比べで作り直される
- 前提が2つ以上ある段も、`plan`が全部の前提を見るので、揃うまで走らない
- job queueの側は、Rakefileを読まなくてよい

## 拡張

| 拡張のしかた | 例 |
| --- | --- |
| taskのclassを足す | `FileTask`の子で時刻の取り方を上書きし、`Picorake.define_task(klass, ...)`でDSLのmethodにする |
| `sh`の中身 | `sh "git", "fetch"`のargv形式だけを持つ。`Picorake::Spawn`でshellを通さずに起こし、出力を流す。1語の文字列に空白があれば`ArgumentError` |
| 前提と動作を後から足す | `enhance` |
| 走り手を足す | ライブラリの`plan`・`needed?`・`execute`を読む。登録は要らない |

拡張は、Rakefileが読む純Rubyのfileか、picorakeに依存するmrbgem(`spec.add_dependency "picorake"`)として置く。

## 外のmrbgemとの関係

- 芯のgem(`picorake`)は、PicoRubyの組み込みのclassと`picoruby-time`に頼り、mrubyでは`mruby-string-ext`にも頼る。ファイル、IO、`ENV`に触らないので、ブラウザやマイコンのVMにもそのまま入る。`load`だけはVMの`load`を使い、mruby/cでは`Sandbox`で読む
- 芯はmrubyとmruby/cの両方で動く。mruby/cは`picoruby-`で始まるgemのmrblibだけを読むので、mruby/cでは芯の`mrblib/`のfileを`require`で読む
- 芯のcodeは、mruby/cにある機能だけで書く。`Hash#has_key?`、`object_id`の比較、`Proc.new`を使い、moduleのinstance変数の代わりに`Picorake::STATE`を使う
- CLIのgem(`picorake-cli`)が、`FileTask`の時刻、`ENV`、`load`を持つ。`File::Stat`と`Dir`は、hostでは`picorake-bin`が依存するgemから、R2P2ではfirmwareのfile systemのgemから来る
- hostの実行fileのgem(`picorake-bin`)が、`main`と`sh`を持ち、それに要るgemに依存する。picorakeのgemどうしの依存は`gemdir:`で同じcheckoutの中を指すので、組み込む側は要るgemを1つ足せば、同じcommitの依存先が揃う
- 配る`picorake`のCLIは、標準のgemの組を持つ。それ以上が要るprojectは、自分のVMのbuild構成に`picorake-bin`と自分のgemを足して焼く
- build構成からは`conf.gem github: "bash0C7/picorake", path: "mrbgems/picorake-bin", checksum_hash: <commit>`で読む。手元のcheckoutからは`conf.gem gemdir:`で読む
- upstreamのPicoRubyの`picoruby-*`の名前は使わない
- VMに組み込むときは、PicoRubyのcommitとCRubyの版を組み込む側のbuildが決め、picorakeは持ち込まない。組み込む側は`PICORUBY_SHA=<commit> bin/test`で自分のPicoRubyを確かめる。コマンドとして焼くときだけ、`bin/picoruby-vm`の`SHA`と`.ruby-version`で固定する

## repoの形

```text
mrbgems/
  picorake/        芯(mrbgem.rake、mrblib/)
  picorake-spawn/  shellを通さずargvから外のcommandを起こす
  picorake-cli/    CLI、FileTaskの時刻
  picorake-bin/    hostの実行fileとsh
build_config/      CLIのVM(mruby)と、testに使うfemtoruby(mruby/c)を焼く構成
bin/               PicoRubyを固定commitで取ってVMを焼く(picoruby-vm)、testを回す(test)、R2P2のshellに置くfileを書く(r2p2-files)
test/core/         芯のpicotest。mrubyとmruby/cの両方で回す
test/cli/          CLIを同じVMの中で続けて呼ぶpicotest。mrubyとmruby/cの両方で回す
test/host/         picorakeコマンドとspawnのpicotest。mrubyで回す
.ruby-version      コマンドを焼くCRubyの版
.github/workflows/ 固定したPicoRubyでのtest(test.yml)と、PicoRubyのmasterでの定期のtest(picoruby-master.yml)
docs/plan.md
```

## 配り方

- `picorake`のCLIは、自分のHomebrewのtap(`bash0C7/homebrew-tap`)に、焼いた物(bottle)付きのformulaで置く。入れる側でCRubyは要らない
- upstreamのPicoRubyには安定版のtagが無いので、picorakeの版ごとにPicoRubyのcommitを固定する

## 進める順

1. 芯(`Task`、`FileTask`の決まり、namespace、desc、引数、前提の解決、循環の検出、`enhance`、`plan`)と、今すぐ走らせる走り手
2. `picorake-spawn`、`picorake-bin`(CLI、`File::Stat`の時刻、`sh`、`ENV`)
3. R2P2-ESP32のmrubyのfirmwareに`picorake-cli`を焼き、shellの`PATH`の`/bin`に`Picorake::CLI.run(ARGV)`の1行の`/bin/picorake`を置く。板の上でcompileするのは、この1行とRakefileだけにする。shellはjobの間でVMの定数と`ENV`を持ち越すので、CLIは走るたびに`Picorake.application`を作り直し、`NAME=VALUE`を走り終えたら戻す
4. Homebrewのtapで配る

## 確かめていないこと

- `conf.gem github:`で、repoの中の`mrbgems/`の下のgemを指せるか
- Linux、Windows、R2P2、ブラウザで、外のRakefileを読めるか(build構成を読んだだけ)
- ブラウザとマイコンのVMで、picotestを回す方法
- R2P2のmruby/cのfirmwareと、ESP32以外のR2P2で、shellから`picorake`が動くか
- 板の上でRakefileをcompileするときに、sourceの大きさに対してheapをどれだけ使うか
- 約束の範囲のRakefileを、CRubyのrakeが同じに読むか
- CLIの起動が、CRubyのrakeより速いか
