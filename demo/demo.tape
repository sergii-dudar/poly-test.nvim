# The demo of the README. Render it with `demo/render.sh` (it builds the project and sets DEMO_PROJECT).
#
# The tape drives the Neovim of this machine with its real config, jdtls and poly-test.nvim. Keys:
#   <leader>ta  run all tests              <leader>tt  run the nearest test
#   j, <CR>     in the Trouble list: go to the line of the failure
#   <C-s>       save
# The font is smaller than in a usual tape: the tree view takes 65 columns, and the source lines
# must fit next to it (the screen has 133 columns and 37 rows).
# After `Escape` there is always a `Sleep`: without it the terminal reads Escape and the next key as
# one Alt key.
Output demo.gif

Set Shell "bash"
Set FontFamily "CaskaydiaCove Nerd Font"
Set FontSize 32
Set Width 2560
Set Height 1440
Set Padding 0
Set TypingSpeed 40ms
Set Framerate 30

# Hidden: start the editor on the test class and wait for jdtls (it compiles the test classes).
Hide
Type "cd $DEMO_PROJECT && clear && nvim -i NONE '+call cursor(7, 1)' src/test/java/com/acme/order/PriceCalculatorTest.java" Enter
Sleep 30s
Show

# 1. all tests: the tree view, a sign on each test, the failure in Trouble
Sleep 1500ms
Space
Type "ta"
Sleep 4500ms

# 2. the Trouble list has the focus: go to the line of the failure
Type "j"
Sleep 400ms
Type "j"
Sleep 700ms
Enter
Sleep 2500ms

# 3. correct the expected value and save
Type "f1"
Sleep 400ms
Type "cw900"
Sleep 500ms
Escape
Sleep 500ms
Ctrl+S
Sleep 1500ms

# 4. the nearest test: only this test runs, and the tree view takes its result
Space
Type "tt"
Sleep 4500ms

Hide
Type ":qa!" Enter
Sleep 2s
