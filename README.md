Bash Json Parser
================

`json-parse` reads one JSON document from standard input and returns its value
through the global Bash variable `JSONREPLY`. It uses Bash syntax and builtins
and runs in the calling shell.

This is meant for educational purposes only - literally don't expect anything to
work in this repo at all lol. It was made for entertainment purposes on YouTube
(linked below).

Usage
-----

Source the file in Bash 5.3 or newer. Check the return status before reading
`JSONREPLY`.

```bash
source ./json-parse.bash

json-parse <<< '{"foo":"bar"}' || exit 1
printf '%s\n' "${JSONREPLY[foo]}"
# => bar
```

For a file, use `json-parse < document.json`. A pipeline can run the function
in a subshell, so the parent shell may never see the result.

The Bash attributes depend on the JSON value.

```bash
json-parse <<< 5
# JSONREPLY will be "5" with "-i" set

json-parse <<< '"hello"'
# JSONREPLY will be "hello" with no flags set

json-parse <<< '["foo","bar"]'
# JSONREPLY will be ("foo", "bar") with "-a" set

json-parse <<< '[1,2]'
# JSONREPLY will be ("1", "2") with "-ai" set

json-parse <<< '{"foo":"bar"}'
# JSONREPLY will be ([foo]="bar") with "-A" set

json-parse <<< '{"foo":1}'
# JSONREPLY will be ([foo]="1") with "-Ai" set
```

How it works
------------

1. The **tokenizer** scans input in 1 KiB blocks, skips JSON whitespace,
   validates UTF-8 and decodes string escapes. For `{"n":-2}` it records
   an opening brace, the string `n`, a colon, the integer `-2`, a closing
   brace and an end-of-input marker. Each token packs its byte offset, kind
   and a flag into one integer. The flag tells the parser whether the next
   array slot holds a string or integer value.
2. The **parser** walks the tokens in order. It checks separators, matching
   delimiters, key uniqueness and value types. In this example it builds an
   associative array with the integer attribute. Once the whole document
   passes, it releases the tokens and points `JSONREPLY` at the result using
   a Bash name reference. Reading `${JSONREPLY[n]}` then gives `-2`.

On a parse error, `json-parse` returns status 1 and reports a zero-based byte
offset on stderr. The previous result stays available. If tokenization stops
early, the parser still checks the preceding tokens for an earlier error.

A document ends at EOF. After a syntax error the parser consumes the rest of
stdin. For a pipe or terminal with a positive `TMOUT`, one timed Bash read
buffers the document before tokenization. This keeps the timeout on input and
allows decoding to finish afterwards. A timeout or interruption ends the read.

Known limitations
-----------------

- Values can be strings, integers, flat arrays or flat objects. All values in
  a collection must be strings or all must be integers. Empty arrays and
  objects have the usual `-a` and `-A` attributes.
- Integers must fit in Bash's signed integer range. Bash stores `-0` as `0`.
  Fractions, exponents, booleans and `null` are unsupported.
- Object keys must be nonempty and unique after decoding. For example,
  `"a"` and `"\u0061"` count as the same key.
- Strings must decode to valid UTF-8. Bash variables cannot store a NUL
  byte, so the parser rejects both raw NUL and `\u0000`.

Tests
-----

Run `bash run-tests` from the repository root to parse the sample documents
in `tests/`.

YouTube
-------

Watch me build this live on YouTube.

<a href="https://youtu.be/iIUH4JSJTAw"><img
alt="Bash json parser YouTube Thumbnail"
src="https://i.ytimg.com/vi/iIUH4JSJTAw/maxresdefault.jpg"
/></a>

License
-------

MIT License
