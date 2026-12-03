- Use lowercase for local variables (e.g., `hostname`, `filename`)
- Reserve UPPERCASE for exported environment variables (e.g., `PATH`, `HOME`)

# Temporary Files

- A script that needs temporary files makes its own folder with `mktemp -d`, records the path, and deletes exactly that path when it exits, in a `trap ... EXIT`, so it's deleted after an error or a signal too
- Never clean up temporary files by a pattern (e.g., `rm -rf /tmp/foo-*`): a pattern can match another run's folder that's still in use, or an unrelated folder that happens to share the prefix
- The same goes for a temporary folder on another machine (e.g., over `ssh`): the process that created it deletes it, by the path `mktemp` printed

# Examples

```sh
tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/foo-XXXXXX")
trap 'rm -rf "$tmp_dir"' EXIT
```
