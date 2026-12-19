# poly-test.nvim

Run the tests of the current buffer with one set of keys in eight languages, and see the results in the buffer:
signs, diagnostics, a tree view, the test output and Trouble. [overseer.nvim](https://github.com/stevearc/overseer.nvim)
runs the tests.

![All tests of a Java project, the failure in the tree view and in Trouble, then the nearest test](demo/demo.gif)

## Features

- **Eight languages**: Java (JUnit 5), Rust (cargo nextest), Go (go test), Python (pytest), Bash (bashunit),
  Lua (busted), JavaScript and TypeScript (jest), C# (dotnet test).
- **Run what is at the cursor**: the nearest test, the file, the package, all tests, all or selected modules of a
  multi-module project, one iteration of a parametrized test.
- **Results in the buffer**: a sign on each test and on the class, a diagnostic on the line that failed.
- **Tree view** of the report (package, class, test). Run or debug one test, a class or a package from it.
- **Test output** of the test under the cursor in a split. The test diagnostics in Trouble or in the Snacks
  picker.
- **Debug a test** with [nvim-dap](https://github.com/mfussenegger/nvim-dap). Java and C# attach to the waiting
  test process; the other languages start the debugger directly.
- **Rerun the last test**, or run it again in debug, without the cursor in that test.
- **One test task at a time**: a new run stops the previous one.
- **Your own languages**: register a language module.

## Why another test framework?

I wanted a simple test framework that can run and debug any test, has the functions that I need, and is easy to
extend.

I used [neotest](https://github.com/nvim-neotest/neotest) a lot. After some time, I saw that its way of work did
not fit my needs and how I like to work. I wanted something lighter, but with more functions, faster and more
responsive. Also, some neotest adapters, for example for Java, had many bugs at that time.

[neotest-java](https://github.com/rcasia/neotest-java) is quite good now. I contributed many ideas for
improvements and some fixes to it, and its author does amazing work. But in the end, it is not my way.

## Origin

This plugin is an extraction of working code from my personal Neovim config
([dotfiles](https://github.com/sergii-dudar/dotfiles/tree/master/nvim/.config/nvim)). I used this code there every day
before I moved it to its own repository.

## Requirements

- Neovim 0.13 (the version I use and test with).
- [overseer.nvim](https://github.com/stevearc/overseer.nvim), [nvim-nio](https://github.com/nvim-neotest/nvim-nio),
  [snacks.nvim](https://github.com/folke/snacks.nvim) and [reef.nvim](https://github.com/sergii-dudar/reef.nvim).
- Optional: nvim-dap and [nvim-dap-ui](https://github.com/rcarriga/nvim-dap-ui) for debug runs,
  [trouble.nvim](https://github.com/folke/trouble.nvim) for the Trouble view.
- The test tool and the Tree-sitter parser of each language that you use. Java also needs
  [jdtls](https://github.com/eclipse-jdtls/eclipse.jdt.ls) for the classpath. The docs of each language list the
  details: [Java](docs/java.md), [Rust](docs/rust.md), [Go](docs/go.md), [Python](docs/python.md),
  [Bash](docs/bash.md), [Lua](docs/lua.md), [JavaScript / TypeScript](docs/js.md), [C#](docs/cs.md).

## Install

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
    "sergii-dudar/poly-test.nvim",
    event = "VeryLazy",
    dependencies = {
        "stevearc/overseer.nvim",
        "nvim-neotest/nvim-nio",
        "folke/snacks.nvim",
        "sergii-dudar/reef.nvim",
    },
    opts = {
        languages = {
            java = { junit_jar = "~/tools/java-extensions/junit/junit-platform-console-standalone.jar" },
        },
    },
},
```

`setup()` is necessary: it sets the keys and the `:PolyTest` command. It loads nothing else.

Java needs the JUnit console launcher. `scripts/install_junit_console_launcher.sh` downloads it to
`~/tools/java-extensions/junit/`.

## Keys

The default keys:

- `<leader>tt` run the nearest test, `<leader>td` debug it
- `<leader>tf` run the tests of the file, `<leader>tF` debug them
- `<leader>tp` run one iteration of a parametrized test, `<leader>tP` debug it
- `<leader>ta` all tests, `<leader>tm` selected modules, `<leader>tM` all modules
- `<leader>tl` rerun the last test, `<leader>tD` run the last test again with the other debug flag,
  `<leader>ts` stop
- `<leader>to` show the output of the test under the cursor, `<leader>tO` hide it
- `<leader>tv` tree view, `<leader>tV` open the tree view after each run (on or off), `<leader>tL` load the last
  report from the disk
- `<leader>txx` Trouble, `<leader>txd` diagnostics picker

`keys = false` turns off all keys. Change or turn off one key by its action name:

```lua
opts = {
    keys = { stop = false, run_file = "<leader>xf" },
}
```

The action names are in [lua/poly-test/config.lua](lua/poly-test/config.lua). In the output split, `q` closes it.

## Tree view

`<leader>tv` opens the tree view of the last report on the right side. By default, it also opens after each run
(`<leader>tV` turns this on or off).

- The header shows the number of tests (all, passed, failed, skipped) and the time of the run.
- The tests are in a tree: package, class, test in Java, and the groups of each language in the other languages.
  Each line has a status icon and the time. The failed tests come first.
- A rerun from the tree view marks the tests that run, and the tree updates when the run ends.

The keys in the tree view:

- `<CR>`, `o` or `gd` go to the test in its file
- `r` runs the test, the class or the package under the cursor again, `R` debugs it
- `O` shows the output of the test, `<leader>O` the full Overseer log
- `]d` and `[d` go to the next and the previous failed test
- `<Tab>` or the middle mouse button opens or closes a node
- `V` turns the open after each run on or off
- `<leader>G` builds the tree again from the last report
- `g?` or `<leader>?` shows these keys, `q` closes the tree view

## Options

```lua
opts = {
    open_tree_view_on_finish = true, -- `<leader>tV` changes it and stores the value
    load_buffers = false, -- load the test files with all autocmds (slower; default: only for the signs)
    load_only_buffers_with_error = false,
    languages = {
        java = {
            junit_jar = "~/path/junit-platform-console-standalone.jar", -- required for Java
            java_cmd = nil, -- default: $JAVA_HOME/bin/java, else java
            jvm_args = { "--enable-native-access=ALL-UNNAMED", "-Dspring.output.ansi.enabled=NEVER" },
            agents = {}, -- jar paths or globs, for example "~/.m2/repository/net/bytebuddy/byte-buddy-agent/*/byte-buddy-agent-*.jar"
            dap_attach = nil, -- function(port): your own debug attach
        },
        python = { python_bin = nil },
        bash = { bashunit_bin = nil, bash_bin = nil }, -- bash_bin: bash 4+ for a debug run (default: bash on PATH)
        lua = { debugger_path = nil },
        go = false, -- turns a language off
    },
}
```

Each language also accepts `prepare = function(context) return ok, err end` (runs before each run, for example a
build) and `env = function(context) return { NAME = "value" } end` (the environment of the test task). A list
option replaces the default list.

## Commands and events

- `:PolyTest nearest|file|dir|all|modules|all_modules|param` starts a run. `:PolyTest! ...` debugs it.
- `:PolyTest last|toggle_debug|stop|output|hide_output|load|view|view_on_finish|trouble|diagnostics` are the other
  actions. `:PolyTest param_num N` sets the iteration number (1-based, as in the report) that the prompt of a Java
  parametrized run shows first.
- `User PolyTestPrepare` fires when a run starts, before its prompts. `User PolyTestStart` fires when the prompts
  and the `prepare` hooks passed. The data is `{ test_type, is_debug, filetype }`. Use them for your own
  behaviour, for example to stop other Overseer tasks.
- `:checkhealth poly-test` checks the plugins, the languages and the Java launcher.

## Add a language

```lua
require("poly-test.lang").register({ id = "zig", filetypes = { "zig" }, ... })
```

A language table has a report side (it reads the report files) and a run side (it builds the test command). The
fields are `poly_test.Language` in [lua/poly-test/types.lua](lua/poly-test/types.lua). The plugin declares the
Trouble modes of the built-in languages only: for your language, set `trouble_source` to a mode of your
trouble.nvim `modes` option, or leave it empty. The built-in languages in
[lua/poly-test/lang/](lua/poly-test/lang) are examples. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) shows how
the parts work together.

## Demo

`demo/render.sh` renders the GIF again with [VHS](https://github.com/charmbracelet/vhs). The tape
`demo/demo.tape` drives a real Neovim with jdtls and overseer.nvim, with the keys of my config. The demo project
uses JUnit Jupiter 5.12.2: it must be in the local Maven repository.

## Tests

Run `busted` in the repo root. The specs use the shared test helper of reef.nvim. If reef.nvim is not in
`~/tools/nvim.projects/reef.nvim` or in the lazy.nvim folder, set `REEF_PATH` to its folder.

**Status: beta.** I use the plugin every day, and it has automated tests. The API can still change.

## Thanks

Thank you to the authors of these projects for the ideas:

- [neotest](https://github.com/nvim-neotest/neotest): the test framework of Neovim. The tree view of poly-test has
  the layout of its summary window.
- [neotest-java](https://github.com/rcasia/neotest-java): the Java adapter of neotest.
- [overseer.nvim](https://github.com/stevearc/overseer.nvim): the task runner that runs the tests of poly-test.
