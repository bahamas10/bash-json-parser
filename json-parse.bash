#
# JSON Parser in pure bash
#
# Source this file and call json-parse with a JSON document on stdin.
# JSONREPLY references the native Bash result on success.
#
# Original author: Dave Eddy <ysap@daveeddy.com>
# Date: October 24, 2026
# License: MIT
#

_jp-error() {
	printf '[json-parse] error at offset %d: %s\n' "$1" "$2" >&2
	return 1
}

# Keep the lexer error until the parser has checked the preceding tokens.
_jp-lex-error() {
	_jp_lex_offset=$1
	_jp_lex_message=$2
	return 1
}

# For a timed stream, let Bash enforce TMOUT on one read, as upstream did.
# The lexer subsequently takes bounded slices from this input.
_jp-read-timed() {
	local _jp_status=0 || return 1
	_jp_clock_start=${EPOCHREALTIME/./}
	read -r -d '' _jp_timed_input || _jp_status=$?

	case $_jp_status in
		1) _jp_drained=1;;
		0) _jp_nul=${#_jp_timed_input};;
		*)
			_jp-error "${#_jp_timed_input}" 'input read interrupted or timed out'
			return 1
			;;
	esac
	_jp_timed=1
}

# Consume unread stdin even when tokenization stops in the first block.
# NUL is just another byte here. read -N skips it while discarding input.
_jp-drain() {
	local _jp_discard _jp_status _jp_remaining _jp_now || return 1
	local _jp_budget _jp_whole _jp_fraction _jp_deadline=0 || return 1

	if ((_jp_timed)); then
		# Share the original deadline when draining bytes after a raw NUL.
		printf -v _jp_budget '%.6f' "$TMOUT" 2>/dev/null || _jp_budget=0.000000
		_jp_whole=${_jp_budget%.*}
		_jp_fraction=${_jp_budget#*.}
		if [[ $_jp_whole == +([0-9]) && $_jp_fraction == +([0-9]) &&
			${#_jp_whole} -le 12 && $_jp_budget != 0.000000 ]]; then
			((_jp_deadline = _jp_clock_start + 10#$_jp_whole * 1000000 +
				10#$_jp_fraction))
		fi
	fi

	while :; do
		_jp_status=0
		if ((_jp_deadline)); then
			_jp_now=${EPOCHREALTIME/./}
			((_jp_remaining = _jp_deadline - _jp_now))
			((_jp_remaining > 0)) || break
			printf -v _jp_budget '%d.%06d' \
				"$((_jp_remaining / 1000000))" "$((_jp_remaining % 1000000))"
			read -r -t "$_jp_budget" -N 8192 _jp_discard || _jp_status=$?
		else
			read -r -N 8192 _jp_discard || _jp_status=$?
		fi
		((_jp_status == 1)) && return 0
		((_jp_status == 0)) || break
	done

	_jp-error "$_jp_lex_offset" 'input read interrupted or timed out'
}

# Preserve a short unconsumed suffix for tokens that cross a block boundary.
_jp-fill() {
	local _jp_chunk _jp_status=0 _jp_end || return 1

	((_jp_base += _jp_pos))
	_jp_block=${_jp_block:_jp_pos}
	_jp_pos=0

	if ((_jp_timed)); then
		_jp_chunk=${_jp_timed_input:_jp_base+${#_jp_block}:_jp_block_size}
		if ((_jp_base + ${#_jp_block} + ${#_jp_chunk} == ${#_jp_timed_input})); then
			_jp_eof=1
		fi
	else
		read -r -d '' -n "$_jp_block_size" _jp_chunk || _jp_status=$?
		case $_jp_status in
			0)
				if ((${#_jp_chunk} < _jp_block_size)); then
					_jp_nul=$((_jp_base + ${#_jp_block} + ${#_jp_chunk}))
					_jp_eof=1
				fi
				;;
			1)
				_jp_eof=1
				_jp_drained=1
				;;
			*)
				_jp_drained=1
				_jp-lex-error "$((_jp_base + ${#_jp_block} + ${#_jp_chunk}))" \
					'input read interrupted'
				return 1
				;;
		esac
	fi

	_jp_block+=$_jp_chunk
	_jp_size=${#_jp_block}
	_jp_end=$((_jp_base + _jp_size))
	if ((_jp_end < _jp_base || (_jp_end << 5) >> 5 != _jp_end)); then
		_jp-lex-error "$_jp_base" 'input too large for token offsets'
		return 1
	fi

	return 0
}

# At entry, the cursor points to the backslash and up to 12 bytes are available.
_jp-unicode() {
	local _jp_hex=${_jp_block:_jp_pos+2:4} _jp_cp _jp_low _jp_bytes || return 1
	if [[ $_jp_hex != $_jp_hex4 ]]; then
		_jp-lex-error "$((_jp_base + _jp_pos))" 'invalid Unicode escape'
		return 1
	fi

	_jp_cp=$((16#$_jp_hex))
	((_jp_pos += 6))

	if ((_jp_cp >= 0xd800 && _jp_cp <= 0xdbff)); then
		_jp_hex=${_jp_block:_jp_pos+2:4}
		if [[ ${_jp_block:_jp_pos:2} != '\u' || $_jp_hex != $_jp_hex4 ]]; then
			_jp-lex-error "$((_jp_base + _jp_pos))" 'expected low surrogate'
			return 1
		fi

		_jp_low=$((16#$_jp_hex))
		if ((_jp_low < 0xdc00 || _jp_low > 0xdfff)); then
			_jp-lex-error "$((_jp_base + _jp_pos))" 'invalid low surrogate'
			return 1
		fi

		((_jp_cp = 0x10000 + ((_jp_cp - 0xd800) << 10) + _jp_low - 0xdc00))
		((_jp_pos += 6))
	elif ((_jp_cp == 0)); then
		_jp-lex-error "$((_jp_base + _jp_pos - 6))" 'NUL in Unicode escape'
		return 1
	elif ((_jp_cp >= 0xdc00 && _jp_cp <= 0xdfff)); then
		_jp-lex-error "$((_jp_base + _jp_pos - 6))" 'lone low surrogate'
		return 1
	fi

	# Generate UTF-8 directly so decoding also works in the C locale.
	if ((_jp_cp < 0x80)); then
		printf -v _jp_bytes '\\%03o' "$_jp_cp"
	elif ((_jp_cp < 0x800)); then
		printf -v _jp_bytes '\\%03o\\%03o' \
			"$((192 | _jp_cp >> 6))" "$((128 | (_jp_cp & 63)))"
	elif ((_jp_cp < 0x10000)); then
		printf -v _jp_bytes '\\%03o\\%03o\\%03o' "$((224 | _jp_cp >> 12))" \
			"$((128 | (_jp_cp >> 6 & 63)))" "$((128 | (_jp_cp & 63)))"
	else
		printf -v _jp_bytes '\\%03o\\%03o\\%03o\\%03o' \
			"$((240 | _jp_cp >> 18))" "$((128 | (_jp_cp >> 12 & 63)))" \
			"$((128 | (_jp_cp >> 6 & 63)))" "$((128 | (_jp_cp & 63)))"
	fi

	printf -v _jp_piece '%b' "$_jp_bytes"
}

# Keep a single decoded fragment per input block, including split escapes.
_jp-string-fill() {
	_jp_parts+=("$_jp_fragment")
	_jp_fragment=''
	_jp-fill
}

_jp-string() {
	local _jp_sample _jp_piece _jp_c _jp_width || return 1
	local -a _jp_parts=() || return 1
	local _jp_fragment=$_jp_payload || return 1

	if [[ -z $_jp_t2 ]]; then
		# Strict UTF-8 byte classes exclude overlongs, surrogates and > U+10FFFF.
		local _jp_tail=$'[\200-\277]' || return 1
		_jp_t2=$'[\302-\337]'$_jp_tail
		_jp_t3=$'[\341-\354\356-\357]'$_jp_tail$_jp_tail
		_jp_t3e0=$'\340[\240-\277]'$_jp_tail
		_jp_t3ed=$'\355[\200-\237]'$_jp_tail
		_jp_t4=$'[\361-\363]'$_jp_tail$_jp_tail$_jp_tail
		_jp_t4f0=$'\360[\220-\277]'$_jp_tail$_jp_tail
		_jp_t4f4=$'\364[\200-\217]'$_jp_tail$_jp_tail
	fi

	((_jp_pos += 1 + ${#_jp_fragment}))

	while :; do
		if ((_jp_pos == _jp_size)); then
			if ((_jp_eof)); then
				_jp-lex-error "$((_jp_base + _jp_pos))" 'unterminated string'
				return 1
			fi
			_jp-string-fill || return 1
			continue
		fi

		_jp_c=${_jp_block:_jp_pos:1}
		case $_jp_c in
			'"')
				((_jp_pos++))
				_jp_payload=${_jp_parts[*]}$_jp_fragment
				return 0
				;;

			'\')
				if ((_jp_size - _jp_pos < 12 && !_jp_eof)); then
					_jp-string-fill || return 1
				fi

				case ${_jp_block:_jp_pos+1:1} in
					u)
						_jp-unicode || return 1
						_jp_fragment+=$_jp_piece
						continue
						;;
					'"'|'\'|'/') _jp_piece=${_jp_block:_jp_pos+1:1};;
					b) _jp_piece=$'\b';;
					f) _jp_piece=$'\f';;
					n) _jp_piece=$'\n';;
					r) _jp_piece=$'\r';;
					t) _jp_piece=$'\t';;
					*)
						_jp-lex-error "$((_jp_base + _jp_pos))" \
							'invalid string escape'
						return 1
						;;
				esac
				((_jp_pos += 2))
				;;

			[$'\001'-$'\037'])
				_jp-lex-error "$((_jp_base + _jp_pos))" 'unescaped control byte'
				return 1
				;;
			[$'\200'-$'\377'])
				if ((_jp_size - _jp_pos < 4 && !_jp_eof)); then
					_jp-string-fill || return 1
				fi

				_jp_sample=${_jp_block:_jp_pos:4}
				case $_jp_sample in
					$_jp_t2*) _jp_width=2;;
					$_jp_t3*|$_jp_t3e0*|$_jp_t3ed*) _jp_width=3;;
					$_jp_t4*|$_jp_t4f0*|$_jp_t4f4*) _jp_width=4;;
					*)
						_jp-lex-error "$((_jp_base + _jp_pos))" \
							'invalid UTF-8'
						return 1
						;;
				esac
				_jp_piece=${_jp_sample:0:_jp_width}
				((_jp_pos += _jp_width))
				;;

			*)
				if ((_jp_pos == 0)) && [[ $_jp_block != *$_jp_special ]]; then
					_jp_fragment+=$_jp_block
					_jp_pos=$_jp_size
					continue
				fi

				_jp_sample=${_jp_block:_jp_pos:128}
				if [[ $_jp_sample == *$_jp_special ]]; then
					_jp_piece=${_jp_sample%%$_jp_special}
				else
					_jp_piece=$_jp_sample
				fi
				((_jp_pos += ${#_jp_piece}))
				;;
		esac

		_jp_fragment+=$_jp_piece
	done
}

_jp-number() {
	local _jp_sample _jp_run _jp_mantissa _jp_exponent _jp_fraction || return 1
	_jp_payload=''

	# Every supported Bash integer fits within this bounded spelling.
	while :; do
		_jp_sample=${_jp_block:_jp_pos:16}
		_jp_run=${_jp_sample%%[!0123456789eE.+-]*}
		_jp_payload+=$_jp_run
		if ((${#_jp_payload} > 64)); then
			_jp-lex-error "$_jp_start" 'number too long for a Bash integer'
			return 1
		fi
		((_jp_pos += ${#_jp_run}))
		[[ $_jp_run == "$_jp_sample" ]] || break

		if ((_jp_pos == _jp_size)); then
			((_jp_eof)) && break
			_jp-fill || return 1
		fi
	done

	if [[ $_jp_payload == *[.eE]* ]]; then
		_jp_mantissa=$_jp_payload
		if [[ $_jp_mantissa == *[eE]* ]]; then
			_jp_exponent=${_jp_mantissa#*[eE]}
			_jp_exponent=${_jp_exponent#[+-]}
			if [[ -z $_jp_exponent || $_jp_exponent == *[!0-9]* ]]; then
				_jp-lex-error "$_jp_start" 'invalid exponent'
				return 1
			fi
			_jp_mantissa=${_jp_mantissa%%[eE]*}
		fi

		if [[ $_jp_mantissa == *.* ]]; then
			_jp_fraction=${_jp_mantissa#*.}
			if [[ -z $_jp_fraction || $_jp_fraction == *[!0-9]* ]]; then
				_jp-lex-error "$_jp_start" 'invalid fraction'
				return 1
			fi
			_jp_mantissa=${_jp_mantissa%%.*}
		fi

		if [[ $_jp_mantissa == $_jp_integer_pattern ]]; then
			_jp_tag=$_jp_other_number
			return 0
		fi
	elif [[ $_jp_payload == $_jp_integer_pattern ]]; then
		_jp_tag=$_jp_integer
		return 0
	fi

	_jp-lex-error "$_jp_start" 'invalid number'
}

# The helpers share this call's input window. The grammar reads the token
# array and, on failure, the saved lexer diagnostic.
_jp-tokenize() {
	local _jp_block='' _jp_base=0 _jp_pos=0 _jp_size=0 _jp_eof=0 \
		_jp_start _jp_tag _jp_payload _jp_c \
		_jp_sample _jp_word _jp_spaces || return 1

	local _jp_special=$'["\\\\\001-\037\200-\377]*' \
		_jp_whitespace=$' \t\r\n' \
		_jp_hex4='[[:xdigit:]][[:xdigit:]][[:xdigit:]][[:xdigit:]]' \
		_jp_integer_pattern='?(-)@(0|[1-9]*([0-9]))' || return 1

	local _jp_t2 _jp_t3 _jp_t3e0 _jp_t3ed _jp_t4 _jp_t4f0 _jp_t4f4 ||
		return 1

	until ((_jp_eof)); do
		_jp-fill || return 1
		while ((_jp_pos < _jp_size)); do
			_jp_start=$((_jp_base + _jp_pos))
			_jp_c=${_jp_block:_jp_pos:1}
			case $_jp_c in
				'[') _jp_tag=$_jp_open_array;;
				']') _jp_tag=$_jp_close_array;;
				'{') _jp_tag=$_jp_open_object;;
				'}') _jp_tag=$_jp_close_object;;
				':') _jp_tag=$_jp_colon;;
				',') _jp_tag=$_jp_comma;;

				[$_jp_whitespace])
					if ((_jp_pos == 0)) && [[ $_jp_block != *[!$_jp_whitespace]* ]]; then
						_jp_pos=$_jp_size
						continue
					fi
					_jp_sample=${_jp_block:_jp_pos:256}
					if [[ $_jp_sample == *[!$_jp_whitespace]* ]]; then
						_jp_spaces=${_jp_sample%%[!$_jp_whitespace]*}
					else
						_jp_spaces=$_jp_sample
					fi
					((_jp_pos += ${#_jp_spaces}))
					continue
					;;

				'"')
					# Most keys and short strings fit in one plain ASCII run.
					_jp_sample=${_jp_block:_jp_pos+1:64}
					_jp_payload=${_jp_sample%%$_jp_special}
					if [[ ${_jp_sample:${#_jp_payload}:1} == '"' ]]; then
						((_jp_pos += ${#_jp_payload} + 2))
					else
						_jp-string || return 1
					fi
					_jp_tokens+=("$((_jp_start << 5 | _jp_string))" "$_jp_payload")
					continue
					;;
				[0-9-])
					_jp-number || return 1
					if ((_jp_tag == _jp_integer)); then
						_jp_tokens+=("$((_jp_start << 5 | _jp_tag))" "$_jp_payload")
					else
						_jp_tokens+=("$((_jp_start << 5 | _jp_tag))")
					fi
					continue
					;;

				[tfn])
					case $_jp_c in
						t)
							_jp_word='true'
							_jp_tag=$_jp_true_tag
							;;
						f)
							_jp_word='false'
							_jp_tag=$_jp_false_tag
							;;
						n)
							_jp_word='null'
							_jp_tag=$_jp_null_tag
							;;
					esac

					if ((_jp_size - _jp_pos < ${#_jp_word} && !_jp_eof)); then
						_jp-fill || return 1
					fi
					if [[ ${_jp_block:_jp_pos:${#_jp_word}} != "$_jp_word" ]]; then
						_jp-lex-error "$_jp_start" 'invalid literal'
						return 1
					fi
					((_jp_pos += ${#_jp_word} - 1))
					;;
				*)
					_jp-lex-error "$_jp_start" 'unexpected byte'
					return 1
					;;
			esac

			_jp_tokens+=("$((_jp_start << 5 | _jp_tag))")
			((_jp_pos++))
		done
	done

	if ((_jp_nul >= 0)); then
		_jp-lex-error "$_jp_nul" 'input contains NUL'
		return 1
	fi

	_jp_tokens+=("$(((_jp_base + _jp_pos) << 5 | _jp_end_tag))")
}

_jp-syntax-error() {
	if (((_jp_tokens[_jp_cursor] & 31) == _jp_invalid)); then
		_jp-error "$_jp_lex_offset" "$_jp_lex_message"
		return 1
	fi

	_jp-error "$((_jp_tokens[_jp_cursor] >> 5))" "$1"
}

_jp-value() {
	case $_jp_tag in
		"$_jp_string") _jp_value=${_jp_tokens[_jp_cursor+1]};;
		"$_jp_integer")
			_jp_value=${_jp_tokens[_jp_cursor+1]}
			# Short integers fit even a signed 32-bit result.
			if ((${#_jp_value} > 9)) &&
				! printf -v _jp_value '%d' "$_jp_value" 2>/dev/null; then
				_jp-syntax-error 'integer outside Bash range'
				return 1
			fi
			;;
		"$_jp_other_number"|"$_jp_true_tag"|"$_jp_false_tag"|"$_jp_null_tag")
			_jp-syntax-error 'unsupported JSON value'
			return 1
			;;
		*)
			_jp-syntax-error 'expected string or integer'
			return 1
			;;
	esac

	((_jp_cursor += 1 + (_jp_tag & 1)))
}

# Start on the first member or element and leave the cursor on the closer.
_jp-elements() {
	while :; do
		if ((_jp_closing == _jp_close_object)); then
			if (((_jp_tokens[_jp_cursor] & 31) != _jp_string)); then
				_jp-syntax-error 'expected object key'
				return 1
			fi
			_jp_key=${_jp_tokens[_jp_cursor+1]}
			if [[ -z $_jp_key ]]; then
				_jp-syntax-error 'empty object key'
				return 1
			fi
			if [[ ${_jp_members[$_jp_key]+set} ]]; then
				_jp-syntax-error "duplicate object key ${_jp_key@Q}"
				return 1
			fi
			((_jp_cursor += 2))

			if (((_jp_tokens[_jp_cursor] & 31) != _jp_colon)); then
				_jp-syntax-error 'expected colon'
				return 1
			fi
			((_jp_cursor++))
		fi

		_jp_tag=$((_jp_tokens[_jp_cursor] & 31))
		if ((_jp_tag == _jp_closing)); then
			if ((_jp_closing == _jp_close_object)); then
				_jp-syntax-error 'expected value after colon'
			else
				_jp-syntax-error 'expected value after comma'
			fi
			return 1
		fi
		if ((_jp_element && _jp_element != _jp_tag)); then
			_jp-syntax-error 'expected matching value type'
			return 1
		fi
		_jp-value || return 1
		_jp_element=$_jp_tag

		if ((_jp_closing == _jp_close_object)); then
			_jp_members[$_jp_key]=$_jp_value
		else
			_jp_items+=("$_jp_value")
		fi

		_jp_tag=$((_jp_tokens[_jp_cursor] & 31))
		((_jp_tag == _jp_closing)) && return 0
		if ((_jp_tag != _jp_comma)); then
			_jp-syntax-error 'expected comma or closing delimiter'
			return 1
		fi
		((_jp_cursor++))
	done
}

_jp-parse-tokens() {
	local _jp_cursor=0 _jp_tag=$((_jp_tokens[0] & 31)) \
		_jp_closing=0 _jp_element=0 \
		_jp_key _jp_value _jp_result_name || return 1

	case $_jp_tag in
		"$_jp_open_array")
			local -a _jp_items=() || return 1
			_jp_closing=$_jp_close_array
			;;
		"$_jp_open_object")
			local -A _jp_members=() || return 1
			_jp_closing=$_jp_close_object
			;;
	esac

	if ((_jp_closing)); then
		((_jp_cursor++))
		if (((_jp_tokens[_jp_cursor] & 31) != _jp_closing)); then
			_jp-elements || return 1
		fi
		((_jp_cursor++))
	else
		_jp-value || return 1
	fi

	if (((_jp_tokens[_jp_cursor] & 31) != _jp_end_tag)); then
		_jp-syntax-error 'trailing input'
		return 1
	fi

	# Release token storage before allocating the native result.
	_jp_tokens=()

	# A caller can change the target's attributes through JSONREPLY.
	# Clear arithmetic and case conversions before assigning string data.
	case $_jp_closing in
		"$_jp_close_object")
			_jp_result_name=_jp_object_result
			if ((_jp_element == _jp_integer)); then
				declare -gAi +lu _jp_object_result=() || return 1
			else
				declare -gA +ilu _jp_object_result=() || return 1
			fi

			for _jp_key in "${!_jp_members[@]}"; do
				declare -gA _jp_object_result+=(
					["$_jp_key"]="${_jp_members[$_jp_key]}"
				) || return 1
			done
			;;
		"$_jp_close_array")
			_jp_result_name=_jp_array_result
			if ((_jp_element == _jp_integer)); then
				declare -gai +lu _jp_array_result=("${_jp_items[@]}") || return 1
			else
				declare -ga +ilu _jp_array_result=("${_jp_items[@]}") || return 1
			fi
			;;
		*)
			if ((_jp_tag == _jp_integer)); then
				_jp_result_name=_jp_num_result
				declare -gi +lu _jp_num_result="$_jp_value" || return 1
			else
				_jp_result_name=_jp_string_result
				declare -g +ilu _jp_string_result="$_jp_value" || return 1
			fi
			;;
	esac

	declare -gn JSONREPLY=$_jp_result_name
}

_jp-json-parse() {
	local LC_ALL=C IFS='' || return 1
	local _jp_timed=0 _jp_drained=0 _jp_nul=-1 \
		_jp_clock_start=0 _jp_timed_input='' \
		_jp_lex_offset=0 _jp_lex_message='' _jp_invalid=26 || return 1

	# Bits 1-4 hold the kind. Bit 0 marks an adjacent string payload.
	local _jp_end_tag=0 _jp_open_array=2 _jp_close_array=4 \
		_jp_open_object=6 _jp_close_object=8 \
		_jp_colon=10 _jp_comma=12 _jp_string=15 _jp_integer=17 \
		_jp_other_number=18 _jp_true_tag=20 _jp_false_tag=22 \
		_jp_null_tag=24 _jp_block_size=1024 || return 1
	local -a _jp_tokens=() || return 1

	if [[ ${TMOUT:-0} != 0 && ! -f /dev/stdin ]]; then
		_jp-read-timed || return 1
	fi

	if ! _jp-tokenize; then
		[[ $_jp_lex_message ]] || return 1
		if ((_jp_nul >= 0 && _jp_lex_offset >= _jp_nul)); then
			_jp_lex_offset=$_jp_nul
			_jp_lex_message='input contains NUL'
		fi
		_jp_tokens+=("$_jp_invalid")
		if ((!_jp_drained)); then
			_jp-drain || return 1
		fi
	fi
	((_jp_timed)) && _jp_timed_input=''
	_jp-parse-tokens
}

json-parse() {
	local -
	set +eu
	if ! shopt -q nocasematch && ! shopt -q localvar_inherit; then
		_jp-json-parse || return $?
		return 0
	fi

	set -- "$BASHOPTS"
	shopt -u localvar_inherit nocasematch

	if _jp-json-parse; then
		set -- "$1" 0
	else
		set -- "$1" "$?"
	fi

	[[ :$1: == *:localvar_inherit:* ]] && shopt -s localvar_inherit
	[[ :$1: == *:nocasematch:* ]] && shopt -s nocasematch
	return "$2"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
	# A caller can also source this file with its path as $0.
	return 0 2>/dev/null || :

	json-parse "$@" || exit 1

	declare -p JSONREPLY
	declare -p "${!JSONREPLY}"
	printf 'flags = %s\n' "${!JSONREPLY@a}"
fi
