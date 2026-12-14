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

1. Requires bash 5.3 or newer.
2. Only supports a very small subset of the JSON spec.
3. A number of "-0" is treated as "0" (the sign is lost).
4. The full JSONTestSuite reports failures for unsupported JSON features.
5. If run in a pipeline the JSONREPLY variable will not be set.

Tests
-----

Run the original smoke tests from the repository root with Bash 5.3 or newer:

```sh
./run-tests
```

The [JSONTestSuite](https://github.com/nst/JSONTestSuite) fixtures are an external
Git submodule pinned to a specific upstream commit. Initialize it once from the
repository root (requires network access):

```sh
git submodule update --init -- tests/JSONTestSuite
```

Alternatively, use `git clone --recurse-submodules` when cloning this repository.
After switching branches or pulling a changed submodule reference, rerun the
update command to check out the recorded version.

Run the parsing corpus with Python 3.8+ and Bash 5.3+ (no Python packages required;
runs offline after initialization):

```sh
./run-json-test-suite
./run-json-test-suite --filter 'n_*.json'
./run-json-test-suite --bash /path/to/bash --timeout 10
```

The runner works from any directory and starts a fresh Bash process for each
fixture, passing its original bytes on stdin. It reports required passes/failures
and optional implementation-dependent cases separately. Each case has a
five-second timeout by default. Exit status is 0 when all required expectations
pass, 1 for mismatches/crashes/timeouts, and 2 for setup or argument errors.
Unsupported features still count as failures; the current parser is not expected
to pass the full suite. These tests check acceptance/rejection, not parsed values.
Upstream prefixes define expectations: `y_` must be accepted, `n_` must be
rejected, and `i_` may be accepted or rejected. Crashes and timeouts always fail.
The runner uses only `test_parsing/`, not the upstream transformation tests.
The submodule includes the upstream [MIT license](tests/JSONTestSuite/LICENSE).
This repository stores the dependency URL in `.gitmodules` and its commit as a
Git submodule reference, rather than tracking individual upstream files.

To deliberately update the dependency, fetch in `tests/JSONTestSuite`, check out
the chosen upstream commit there, rerun the tests, then stage and commit
`tests/JSONTestSuite` in this repository to record the new reference.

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
