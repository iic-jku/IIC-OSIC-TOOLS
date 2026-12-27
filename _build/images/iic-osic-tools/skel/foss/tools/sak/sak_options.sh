# shellcheck shell=sh
# ========================================================================
# Long options for sak-drc.sh, sak-lvs.sh and sak-pex.sh
#
# SPDX-FileCopyrightText: 2026-2027 Harald Pretl
# Johannes Kepler University, Department for Integrated Circuits
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
# SPDX-License-Identifier: Apache-2.0
#
# Sourced, not run. Rewrites the positional parameters of the calling script: a long option with a letter becomes that letter, so that the getopts loop of the script handles both forms.
# A long option without a letter becomes one argument, --name or --name=value, which getopts returns as flag "-" with name or name=value in OPTARG.
# The script sets before:
#   SHORT_OPTS   the getopts string, with "-:" for the long options without a letter
#   LONG_OPTS    blank-separated: <name>=<letter> for an option with a letter (SHORT_OPTS tells if it takes a value), <name> for one without a letter, <name>: if that one takes a value
#   ERR_NO_PARAM the exit code for wrong usage
#   usage        a function that prints the usage
# ========================================================================

# JSON_ERROR is the error text of the JSON object in the scripts that have --json
sak_option_error() {
	# shellcheck disable=SC2034
	JSON_ERROR=$1
	echo "[ERROR] $1!"
	exit "$ERR_NO_PARAM"
}

# set SAK_LETTER to the letter of the long option <$1>, to "-" if it has none, to "-:" if it has none and takes a value, empty if it is unknown
sak_option_letter() {
	SAK_LETTER=""
	for _opt in $LONG_OPTS; do
		case "$_opt" in
			"$1="*)	SAK_LETTER=${_opt#*=} ;;
			"$1")	SAK_LETTER="-" ;;
			"$1:")	SAK_LETTER="-:" ;;
		esac
	done
}

_need=""	# the option whose value comes next: a long name, or "short"
_end=0		# 1 after the first argument that is no option, 2 after --
for _arg in "$@"; do
	shift
	if [ -n "$_need" ]; then
		# a value is passed on as it is, also if it looks like an option
		if [ "$SAK_LETTER" = "-:" ]; then
			set -- "$@" "--$_need=$_arg"
		else
			set -- "$@" "$_arg"
		fi
		_need=""
		continue
	fi
	if [ "$_end" -eq 2 ]; then
		set -- "$@" "$_arg"
		continue
	fi
	case "$_arg" in
		--)
			_end=2
			set -- "$@" "$_arg"
			;;
		--*)
			_name=${_arg#--}
			_name=${_name%%=*}
			# getopts stops at the first argument that is no option, so an option behind it would be ignored
			[ "$_end" -eq 1 ] && sak_option_error "Option --$_name must be placed before the cell name"
			if [ "$_name" = "help" ]; then
				[ "$_arg" = "--help" ] || sak_option_error "Option --help takes no value"
				usage
				# --json promises a result object, which the usage is not
				[ "${JSON:-0}" -eq 1 ] && exit "$ERR_NO_PARAM"
				exit 0
			fi
			sak_option_letter "$_name"
			[ -z "$SAK_LETTER" ] && sak_option_error "Unknown option --$_name (--help lists the options)"
			if [ "$SAK_LETTER" = "-:" ]; then
				case "$_arg" in
					*=*)	set -- "$@" "$_arg" ;;
					*)	_need=$_name ;;
				esac
				continue
			fi
			if [ "$SAK_LETTER" = "-" ]; then
				[ "$_arg" = "--$_name" ] || sak_option_error "Option --$_name takes no value"
				set -- "$@" "$_arg"
				continue
			fi
			case "$SHORT_OPTS" in
				*"$SAK_LETTER:"*)
					case "$_arg" in
						*=*)	set -- "$@" "-$SAK_LETTER" "${_arg#*=}" ;;
						*)
							set -- "$@" "-$SAK_LETTER"
							_need=$_name ;;
					esac ;;
				*)
					case "$_arg" in
						*=*)	sak_option_error "Option --$_name takes no value" ;;
					esac
					set -- "$@" "-$SAK_LETTER" ;;
			esac
			;;
		-?*)
			[ "$_end" -eq 1 ] && sak_option_error "Option $_arg must be placed before the cell name"
			set -- "$@" "$_arg"
			# the value of a letter follows it directly or is the next argument
			_rest=${_arg#-}
			while [ -n "$_rest" ] && [ "$_end" -eq 0 ]; do
				_char=${_rest%"${_rest#?}"}
				_rest=${_rest#?}
				# getopts would take the rest as the name of a long option
				[ "$_char" = "-" ] && sak_option_error "Unknown option <$_arg> (--help lists the options)"
				case "$SHORT_OPTS" in
					*"$_char:"*)
						if [ -z "$_rest" ]; then
							_need=short
							SAK_LETTER=$_char
						fi
						break ;;
				esac
			done
			;;
		*)
			_end=1
			set -- "$@" "$_arg"
			;;
	esac
done
# a letter without its value is left to getopts
[ -n "$_need" ] && [ "$_need" != "short" ] && sak_option_error "Option --$_need needs a value"
unset _need _end _arg _name _rest _char _opt
