#!/usr/bin/env bash

# Download to ./automation in current directory
# curl -s https://raw.githubusercontent.com/cdaf/linux/master/install.sh | bash -

# Download specific version and add install directory (/opt/cdaf) to path 
# curl -s https://raw.githubusercontent.com/cdaf/linux/master/install.sh | bash -s -- '2.7.3' '/opt/cdaf'

# Install latest version from GitHub, with custom install path
# curl -s https://raw.githubusercontent.com/cdaf/linux/master/install.sh | bash -s -- -INSTALL_PATH '/opt/cdaf'

# If working in a cloned repository, you can set the install path directly without downloading the script.
# curl -s -f https://raw.githubusercontent.com/cdaf/linux/refs/heads/master/provisioning/addPath.sh | bash -s -- $(pwd)/automation

# Optional environment variables, alternative to downloading and passing arguments.
# export CDAF_INSTALL_VERSION = '2.7.3'
# export CDAF_INSTALL_PATH=/opt/cdaf

function executeExpression {
	echo "$1"
	eval "$1"
	exitCode=$?
	# Check execution normal, anything other than 0 is an exception
	if [ "$exitCode" != "0" ]; then
		echo "[$scriptName][ERROR] $EXECUTABLESCRIPT returned $exitCode"
		exit $exitCode
	fi
}  

scriptName='install.sh'

# Arguments, positional VERSION INSTALL_PATH are supported as well as named options
version=''
installPath=''
HELP=''
parameterNames=(version installPath)
positionalArguments=()
namedParameters=()
while [ $# -gt 0 ]; do
	option=$(echo "$1" | tr '[A-Z]' '[a-z]')
	case "$option" in
		-help|--help|-h)
			HELP='yes'
			;;
		-version|--version|-install_path|--install_path)
			if [ $# -lt 2 ] || [[ "$2" == -* ]]; then
				echo "[$scriptName][ERROR] Missing value for $1. Use -help for usage." >&2
				exit 2
			fi
			parameterName=$(echo "${option#-}" | tr '[a-z]' '[A-Z]')
			parameterName="${parameterName#-}"
			case "$parameterName" in
				VERSION) parameterName='version' ;;
				INSTALL_PATH) parameterName='installPath' ;;
			esac
			shift
			printf -v "$parameterName" '%s' "$1"
			namedParameters+=("$parameterName")
			;;
		--)
			shift
			positionalArguments+=("$@")
			break
			;;
		-*)
			echo "[$scriptName][ERROR] Unknown option $1. Use -help for usage." >&2
			exit 2
			;;
		*)
			positionalArguments+=("$1")
			;;
	esac
	shift
done

if [ -n "$HELP" ]; then
	echo
	echo "[$scriptName] Usage: $scriptName [[-VERSION] <version>] [[-INSTALL_PATH] <path>] [-help|-h]"
	echo
	echo "  -VERSION       Optional, positional (first argument). Defaults to edge from GitHub."
	echo "                 The CDAF_INSTALL_VERSION environment variable is used when omitted."
	echo "  -INSTALL_PATH  Optional, positional (second argument). Defaults to ./automation."
	echo "                 The CDAF_INSTALL_PATH environment variable is used when omitted."
	echo "                 Supplying a path explicitly also adds it to PATH."
	echo "  Named options accept one or two leading dashes and are case-insensitive."
	echo "  Positional arguments fill parameters not supplied by name. Use -- to end options."
	echo "  -help, -h      Display this message and exit."
	echo
	exit 0
fi

# Bind positional values to parameters not supplied by name, regardless of option order.
positionIndex=0
for parameterName in "${parameterNames[@]}"; do
	named=''
	for namedParameter in "${namedParameters[@]}"; do
		if [ "$parameterName" == "$namedParameter" ]; then named='yes'; break; fi
	done
	if [ -z "$named" ] && [ "$positionIndex" -lt "${#positionalArguments[@]}" ]; then
		printf -v "$parameterName" '%s' "${positionalArguments[$positionIndex]}"
		positionIndex=$((positionIndex + 1))
	fi
done
if [ "$positionIndex" -lt "${#positionalArguments[@]}" ]; then
	echo "[$scriptName][ERROR] Too many positional arguments. Use -help for usage." >&2
	exit 2
fi

echo "[$scriptName] --- start ---"
if [ -z "$version" ]; then
	if [ -z "$CDAF_INSTALL_VERSION" ]; then
		echo "[$scriptName]   version           : (not passed, use edge from GitHub)"
	else
		if [[ "$CDAF_INSTALL_VERSION" == 'Edge' ]]; then
			echo "[$scriptName]   version           : (using edge from GitHub based on CDAF_INSTALL_VERSION)"
		else
			version="$CDAF_INSTALL_VERSION"
			echo "[$scriptName]   version           : $version (based on CDAF_INSTALL_VERSION)"
		fi
	fi
else
	echo "[$scriptName]   version           : $version (use published version from cdaf.io)"
fi

if [ -z "$installPath" ]; then
	if [ -z "$CDAF_INSTALL_PATH" ]; then
		installPath='./automation'
		echo "[$scriptName]   installPath       : $installPath (default)"
	else
		installPath="$CDAF_INSTALL_PATH"
		echo "[$scriptName]   installPath       : $installPath (from CDAF_INSTALL_PATH)"
	fi
else
	CDAF_INSTALL_PATH="$installPath"
	echo "[$scriptName]   installPath       : $installPath (install and add to PATH)"
fi

if [ -d "${installPath}" ]; then
	executeExpression "find \"${installPath}\" -mindepth 1 -delete"
else
	executeExpression "mkdir -p \"${installPath}\""
fi

# Convert to absolute path
installPath=$(echo "$(cd "$(dirname "$installPath")"; pwd)/$(basename "$installPath")")

if [ -z "$version" ]; then
	test="`unzip 2>&1`"
	if [ $? -ne 0 ]; then
		echo "unzip, not installed, installing"
		executeExpression "curl -s https://raw.githubusercontent.com/cdaf/linux/master/provisioning/base.sh | bash -" # default package is unzip
		test="`unzip 2>&1`"
		if [ $? -ne 0 ]; then
			echo "Could not install unzip!"; exit 4624
		else
			IFS=' ' read -ra ADDR <<< $test
			test=${ADDR[1]}
			echo "  unzip             : $test"
		fi
	else
		IFS=' ' read -ra ADDR <<< $test
		test=${ADDR[1]}
		echo "  unzip             : $test"
	fi
	executeExpression "curl -s https://codeload.github.com/cdaf/linux/zip/master --output linux-master.zip"
	executeExpression "unzip -qq -o linux-master.zip"
	executeExpression "rm linux-master.zip"

	executeExpression "cd linux-master/automation"
	executeExpression "mv * ${installPath}"
	executeExpression "cd ../.. && rm -rf linux-master"
else
	if [ -d "automation" ]; then
		executeExpression "rm -rf automation"
	fi
	executeExpression "curl -s https://cdaf.io/static/app/downloads/LU-CDAF-${version}.tar.gz | tar -xz"
	if [ ! -z "$CDAF_INSTALL_PATH" ]; then
		executeExpression "cd automation"
		executeExpression "mv * ${installPath}"
		executeExpression "cd .. && rm -rf automation"
	fi
fi

if [ ! -z "${CDAF_INSTALL_PATH}" ]; then
    executeExpression "curl -s -f https://raw.githubusercontent.com/cdaf/linux/refs/heads/master/provisioning/addPath.sh -o ${installPath}/addPath.sh"
    executeExpression "chmod +x ${installPath}/addPath.sh"
    executeExpression "${installPath}/addPath.sh ${installPath}/remote"
    executeExpression "${installPath}/addPath.sh ${installPath}"
fi

echo "[$scriptName] --- end ---"
