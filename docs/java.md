# Java test integration (JUnit 5)

poly-test runs JUnit 5 tests with the JUnit console launcher (`junit-platform-console-standalone.jar`). The
classpath comes from jdtls. The launcher writes JUnit XML reports to `<module>/target/junit-report` (Gradle:
`<module>/build/junit-report`), and the report core shows the results.

## Requirements

- [jdtls](https://github.com/eclipse-jdtls/eclipse.jdt.ls), attached to the project. It gives the classpath of
  the test JVM and the implementations of an abstract test class. It also compiles the test classes: poly-test
  runs only what jdtls compiled.
- The JUnit console launcher. Set its path with the option `junit_jar`. `scripts/install_junit_console_launcher.sh`
  downloads the newest 6.1.x to `~/tools/java-extensions/junit/`.
- The Tree-sitter parser `java`.
- For a debug run: nvim-dap with the `java` adapter (nvim-jdtls registers it), or your own `dap_attach`.

## Options (`languages.java`)

```lua
java = {
    junit_jar = "~/tools/java-extensions/junit/junit-platform-console-standalone.jar", -- required
    java_cmd = nil, -- a path, or a function that returns one; default $JAVA_HOME/bin/java, else java
    jvm_args = { "--enable-native-access=ALL-UNNAMED", "-Dspring.output.ansi.enabled=NEVER" },
    agents = {
        "~/tools/jmockit/jmockit.jar",
        "~/.m2/repository/net/bytebuddy/byte-buddy-agent/*/byte-buddy-agent-*.jar", -- a glob: the last match wins
    },
    prepare = nil, -- function(context) return ok, err end: runs before each run (for example a jdtls build)
    env = nil, -- function(context) return { NAME = "value" } end: the environment of the test task
    dap_attach = nil, -- function(port): your own debug attach
}
```

- An agent jar that does not exist is skipped, with one warning in the session. The order of `agents` is the
  order of the `-javaagent:` arguments. For a glob, the last match in version order is used (the newest version:
  `1.14` comes after `1.9`).
- Without the launcher jar, a run shows an error with the option name and the install script, and starts no JVM.

## Test types

| Key | JUnit selector |
|---|---|
| nearest (`<leader>tt`) | `--select-method=<class>#<method>(<parameter types>)`; `javap` reads the parameter types of the compiled method |
| param (`<leader>tp`) | asks for the test number (1-based; the prompt shows the last number, or the one of `:PolyTest param_num N`) and runs `--select-iteration=method:...[N-1]` |
| file (`<leader>tf`) | `--select-class=<class>` |
| dir (`r` on a package in the tree view) | `--select-package=<package>` |
| all (`<leader>ta`) | `--scan-class-path=<test classes of the module>` |
| modules / all_modules (`<leader>tm` / `<leader>tM`) | one launcher run for each module with test classes, chained; `<leader>tm` opens a module picker |

- **Abstract test class**: nearest and file run the implementation. jdtls finds them (all subtypes, also below an
  abstract subclass, from the jdtls client of the current buffer); with more than one, a picker opens. A dismissed
  picker runs nothing.
- **Test classes**: the launcher includes classes whose names end with `Test`, `Tests`, `IT` or `Spec`, and the
  engine `junit-jupiter`. Stdout and stderr of each test are captured into the report.
- **Debug**: the JVM starts with `-agentlib:jdwp=transport=dt_socket,server=y,suspend=y,address=5005` and waits.
  When the output shows `Listening for transport dt_socket at address: 5005`, the debugger attaches (option
  `dap_attach`, else a `java` attach config of nvim-dap). The test output goes to the nvim-dap-ui console. When
  the attach fails, an error shows and the task stops, so the JVM does not wait for a debugger.
- **Debug toggle** (`<leader>tD`): the last nearest or param run again, with the other debug flag, from any Java
  buffer of the project.

## Guards

A run that does not fit the cursor stops before it builds a command:

- `✋ Cursor is in main method, not in a test`
- `✋ Cursor is not in a test method`
- `✋ This is a main class, not a test`
- `✋ Current file is not a test`

A file under `src/test/` or a class with test methods counts as a test file.

## Report

The report side reads `TEST-*.xml`, merges the iterations of a parametrized test into one result, keeps nested
classes apart (`com.acme.FooTest$Inner#test`), and takes the error line from the stack trace. A class index of
each module maps a class to its file; a class that is not in the module of the report comes from the same kind of
index of the workspace (Neovim's cwd). The index knows the Maven and Gradle layout (`src/<set>/java/`); a file in
another source folder is found by the end of its path. [ARCHITECTURE.md](ARCHITECTURE.md) has the details.

## Files

```
lua/poly-test/lang/java/
├── init.lua       — the language table (report side + run side), guards, debug attach
├── junit.lua      — command builder (selectors, modules, agents, debug toggle)
├── junit-xml.lua  — JUnit XML parser
├── report.lua     — report side (class index, Tree-sitter positions, ids, diagnostics)
├── javap.lua      — parameter types of a test method from `javap`
└── jdtls.lua      — the implementations of an abstract class
```
