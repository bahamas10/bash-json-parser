Bash Json Parser
================

JSON Parser in pure bash

Exposes a `json-parse` function that will read a JSON string given on stdin
and sets a global variable JSONREPLY with the parsed data.

This is meant for educational purposes only - literally don't expect anything to
work in this repo at all lol. It was made for entertainment purposes on YouTube
(linked below).

Usage
-----

```bash
json-parse <<< '{"foo":"bar"}' || exit 1
echo "${JSONREPLY[foo]}"
# => "bar"
```

```bash
json-parse <<< 5
# JSONREPLY will be "5" with "-i" set

json-parse <<< "hello"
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

Known Limitations
-----------------

1. Does not work if your code uses `set -e`.
2. Does not work if your code uses `set -u`.
3. Requires bash 5.3 or newer.
4. Only supports a very small subset of the JSON spec.
5. A number of "-0" is treated as "0" (the sign is lost).
6. The test suite sucks lmao.
7. If run in a pipeline the JSONREPLY variable will not be set.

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
