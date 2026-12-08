- Use real headers (`## Foo`) instead of bold-as-header (`**Foo:**`)
- Never hard-wrap text or add whitespace for alignment or looks. Write each paragraph and each list item on one line, and let the editor wrap it. E.g., don't break a list item over several lines with its continuation lines indented to line up under its text. Padding table cells (see Tables) is the one exception.
- Never indent anything under a list item, e.g., code blocks, images, tables, or follow-on paragraphs. Keep it flush left after the item instead, and number the items after it explicitly so the list carries on from the right number. E.g., don't indent a code block under a numbered step so it sits inside the list.
- Never use hierarchical (nested) lists. Keep every list flat, and use headers to group items instead. E.g., don't do `1. Foo` followed by indented sub-items; instead use a header (`### Foo`) followed by a flat list.

# Code Pointer Format

When referencing code in Markdown files, use a two-block format: a `grep` fenced code block with the file path in `file:line:col:` format, followed by a language-specific fenced code block with the code snippet.

~~~
``` grep
~/Developer/Scratch/C/hello_world.c:3:1:
```

``` c
int main() {
    printf("hello, world\n");
}
```
~~~

If no code block follows, use just the file path without the `grep` block:

~~~
`~/Developer/Scratch/C/hello_world.c`
~~~

If the code is only inline, use the normal:

~~~
`printf("hello, world\n");`
~~~

## Code Pointer Rules

- Every file reference must use the code pointer format. Never reference a file as bare text, inline code, or in a table without a proper code pointer link.
- When referencing a specific location in a file (e.g., a class, function, or line), always include the exact line number. Never reference a specific part of a file without a line number.
- Never put `'s` after inline code. E.g., write `foo` `bar:` instead of `foo`'s `bar:`. The possessive creates rendering conversion issues.

# Tables

- Pad every cell with spaces so the pipes line up in each column and the table reads as a table in plain text. Make each column as wide as its widest cell, and make the dash row match that width.
- Put code-like identifiers (file names, project names, commands, flags, paths) in code style, in tables as everywhere else.

~~~
| Name         | Description                  |
| ------------ | ---------------------------- |
| `foo`        | The first thing.             |
| `<path>/bar` | A longer description of bar. |
~~~

# Man Pages

Man page sources are the Markdown files in `~/Developer/Dotfiles/install/man/md`.

- Only document official, default bindings (never add custom bindings added, e.g., by dotfile configs).
- Write bindings in the notation the software itself uses (e.g., `<C-a>` for Vim, matching `:help key-notation`).
