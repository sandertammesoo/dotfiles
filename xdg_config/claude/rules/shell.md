# Shell

The Bash tool runs zsh. Quote glob arguments (`--include='*.sh'`).

- A glob with no match stops the whole command, and `(N)` does not work here. In a `for` loop or an array, put
  `setopt nullglob;` first in the same command. As a command argument use `find dir -name '*.json'`: with nullglob,
  `ls *.x` lists the whole directory.
- Put braces around a variable that a colon follows: `git show "${ref}:app/x.php"`. zsh reads `$ref:a` as a path modifier.
- Split a whitespace list held in a variable with `${=files}`: `for f in ${=files}`. zsh keeps an unquoted `$files` as one word.
- Start each command that runs in a repo with `cd <absolute path> &&`. The auto mode classifier reviews a command
  without the shell's current directory, so a command without its own `cd` can get no verdict and must run again.
  Send Bash calls for different repos in separate responses: parallel calls that `cd` into different repos also get
  no verdict.
- For a regex edit in place, use `perl -pi -e 's/\bold\b/new/g' <file>`. macOS `sed` ignores `\b`, changes
  nothing, and exits 0.
