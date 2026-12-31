# tree-sitter-cpp misparses a declaration in a for-loop condition

Report this to [tree-sitter-cpp](https://github.com/tree-sitter/tree-sitter-cpp/issues).
Reproduced on 2026-12-22 with parser revision `c009222808634c1014f82438d4883753516a2c24`.

## Minimal reproducer

```cpp
void g();
void f() {
    for (; int x = 1; ) {
        g();
        if (!x) {}
    }
}
```

Save as `repro.cpp`. Clang accepts `clang++ -std=c++20 -pedantic-errors -fsyntax-only repro.cpp`.
Open it in Neovim and run `:InspectTree`. Keep the call to `g()` because the statements after the
loop header affect error recovery.

Expected a `for_statement` with a declaration as its condition and an `if_statement` in its body.
Instead the parser produces `ERROR` nodes and reads `if` as the function name in a
`call_expression`. On the `if`, `:Inspect` shows both `@variable` and `@function.call`.
Didecolors then hashes the text `if` and colors it green.

## Cause and upstream fix

C++ allows a [condition declaration](https://eel.is/c++draft/stmt.pre) in a
[traditional for loop](https://eel.is/c++draft/stmt.for). The C++ grammar inherits
`_for_statement_body` from C. Its middle clause accepts an expression or comma expression.
The C++ rule for `condition_clause` already handles declarations in `if` and `while`.

Check [the C++ grammar](https://github.com/tree-sitter/tree-sitter-cpp/blob/master/grammar.js)
and [the C rule](https://github.com/tree-sitter/tree-sitter-c/blob/master/grammar.js).
Extend the C++ rule for the middle clause to accept a condition declaration. Keep the two
semicolons in the loop header. Add corpus tests for a declaration, an expression, an omitted
condition and an ordinary range-based loop. Check the parse tree for the nested `if` too.

## Local regression case

In `~/.config/nvim/colors/bad_examples/colored_if.cpp`, the trigger is line 244.

```cpp
for (bool isFirstBatch = true; auto batch = readBatch(); isFirstBatch = false) {
```

The parser reads `if` as an identifier on lines 247, 249 and 257. It also misreads `const` on
lines 280, 318 and 346. In a scratch copy, changing only the condition to `batch = readBatch()`
restored all three `if_statement` nodes. This is a parsing experiment only. A real C++ assignment
would require an existing `batch` and could change its lifetime.

An unrelated error around `THROW_ERROR` on line 203 remains. Check the affected tokens directly
when verifying the upstream fix. Skipping entire `ERROR` subtrees would hide valid names across
almost the whole file, since one error spans lines 14 through 371.
