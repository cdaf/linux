#!/usr/bin/env bash

# Emulate calling the package and deploy process as it would be from the automation toolset, e.g. Bamboo or Jenkings. 
# Workspace with temp space. The variables provided in Jenkins are emulated in the scripts themselves, that way the scripts remain portable, i.e. can be used in other CI tools.

function executeExpression {
	echo "[$scriptName] $1"
	eval $1
	exitCode=$?
	# Check execution normal, anything other than 0 is an exception
	if [ "$exitCode" != "0" ]; then
		echo "$0 : Exception! $EXECUTABLESCRIPT returned $exitCode"
		exit $exitCode
	fi
}  

# Consolidated Error processing function
#  required : error message
#  optional : exit code, if not supplied only error message is written
function ERRMSG {
	if [ -z "$2" ]; then
		echo; echo "[$scriptName][WARN]$1"
	else
		echo; echo "[$scriptName][ERROR]$1"
	fi
	if [ ! -z "$CDAF_ERROR_DIAG" ]; then
		echo; echo "[$scriptName] Invoke custom diag CDAF_ERROR_DIAG = $CDAF_ERROR_DIAG"; echo
		eval "$CDAF_ERROR_DIAG"
	fi
	if [ ! -z "$2" ]; then
		echo; echo "[$scriptName] Exit with LASTEXITCODE = $2" ; echo
		exit $2
	fi
}

scriptName=${0##*/}

# Arguments, positional ACTION is supported as well as named options
ACTION=''
RELEASE=''
OPT_ARG=''
SKIPENV=''
HELP=''
while [ $# -gt 0 ]; do
	option=$(echo "$1" | tr '[A-Z]' '[a-z]')
	case "$option" in
		-help|--help)
			HELP='yes'
			;;
		-skipenv|--skipenv)
			SKIPENV='yes'
			;;
		-action|--action)
			shift
			ACTION="$1"
			;;
		-release|--release)
			shift
			RELEASE="$1"
			;;
		-opt_arg|--opt_arg)
			shift
			OPT_ARG="$1"
			;;
		*)
			if [ -z "$ACTION" ]; then
				ACTION="$1"
			fi
			;;
	esac
	shift
done

if [ -n "$HELP" ]; then
	echo
	echo "[$scriptName] Usage: $scriptName [[-ACTION] <action>] [-RELEASE <release>] [-OPT_ARG <optional argument>] [-skipenv] [-help]"
	echo
	echo "  -ACTION  Optional, positional (first argument). One of:"
	echo "             cionly       build and package only"
	echo "             buildonly    build only"
	echo "             packageonly  package only"
	echo "             cdonly       delivery only, build number is not incremented"
	echo "           When not supplied, CI and CD are both executed."
	echo "  -RELEASE Optional, forwarded to the delivery process (delivery.sh / release.sh)."
	echo "  -OPT_ARG Optional, forwarded to the delivery process (delivery.sh / release.sh)."
	echo "  -skipenv Do not load environment variables from .env in the solution root."
	echo "  -help    Display this message and exit."
	echo
	exit 0
fi

# Reload any environment variables
if [ -f "/etc/bash.bashrc" ]; then
	source /etc/bash.bashrc
fi
if [ -f "~/.bashrc" ]; then
	source ~/.bashrc
fi

echo; echo "[$scriptName] --------------------"
echo "[$scriptName] Initialise Emulation"
echo "[$scriptName] --------------------"

# Find the solution root early so .env can be loaded from it
for directoryName in $(find . -maxdepth 1 -mindepth 1 -type d); do
	if [ -f "$directoryName/CDAF.solution" ] && [ "$directoryName" != "$LOCAL_WORK_DIR" ] && [ "$directoryName" != "$REMOTE_WORK_DIR" ]; then
		SOLUTIONROOT="$directoryName"
	fi
done
if [ ! -z "$SOLUTIONROOT" ]; then
	export SOLUTIONROOT="$( cd "$SOLUTIONROOT" && pwd )"
fi

if [ -z "$SKIPENV" ] && [ ! -z "$SOLUTIONROOT" ] && [ -f "$SOLUTIONROOT/.env" ]; then
	echo "[$scriptName]   Loading environment variables from $SOLUTIONROOT/.env"
	while IFS= read -r line || [ -n "$line" ]; do
		line="${line%$'\r'}"
		if [[ "$line" =~ ^[[:space:]]*([^#=[:space:]][^=]*)=(.*)$ ]]; then
			envName="${BASH_REMATCH[1]}"
			envValue="${BASH_REMATCH[2]}"
			envName="${envName%"${envName##*[![:space:]]}"}"
			envValue="${envValue#"${envValue%%[![:space:]]*}"}"
			envValue="${envValue%"${envValue##*[![:space:]]}"}"
			if [[ "$envName" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
				export "$envName=$envValue"
			fi
		fi
	done < "$SOLUTIONROOT/.env"
fi
if [ -z "${ACTION}" ]; then
	echo "[$scriptName]   ACTION         : (not supplied, options cionly, buildonly, packageonly or cdonly)"
else
	echo "[$scriptName]   ACTION         : $ACTION"
	caseinsensitive=$(echo "$ACTION" | tr '[A-Z]' '[a-z]')
fi

if [ -z "${RELEASE}" ]; then
	echo "[$scriptName]   RELEASE        : (not supplied)"
else
	echo "[$scriptName]   RELEASE        : $RELEASE (forwarded to delivery process)"
fi

if [ -z "${OPT_ARG}" ]; then
	echo "[$scriptName]   OPT_ARG        : (not supplied)"
else
	echo "[$scriptName]   OPT_ARG        : $OPT_ARG (forwarded to delivery process)"
fi

# Use a simple text file (${HOME}/BUILDNUMBER.counter) for incremental build number
if [ -f "${HOME}/BUILDNUMBER.counter" ]; then
	let "BUILDNUMBER=$(cat ${HOME}/BUILDNUMBER.counter|tr -d '\r')" # in case the home directory is shared by Windows and Linux
else
	let "BUILDNUMBER=0"
fi
if [ "$caseinsensitive" != "cdonly" ]; then
	let "BUILDNUMBER=$BUILDNUMBER + 1"
fi
echo $BUILDNUMBER > ${HOME}/BUILDNUMBER.counter
echo "[$scriptName]   BUILDNUMBER    : $BUILDNUMBER"

if [ ! -z "${CDAF_BRANCH_NAME}" ]; then
	REVISION=${CDAF_BRANCH_NAME}
else
	REVISION="release"
fi
echo "[$scriptName]   REVISION       : $REVISION"

workDirLocal="TasksLocal"
workDirRemote="TasksRemote"

# Framework structure
export AUTOMATIONROOT="$( cd "$(dirname "$0")" && pwd )"
echo "[$scriptName]   AUTOMATIONROOT : $AUTOMATIONROOT (derived from invocation)"
CDAF_CORE="${AUTOMATIONROOT}/remote"

printf "[$scriptName]   SOLUTIONROOT   : "
if [ ! -z "$SOLUTIONROOT" ]; then
	echo "$SOLUTIONROOT (CDAF.solution found)"
else
	ERRMSG "[SOLUTION_NOT_FOUND] No directory found containing CDAF.solution, please create a single occurance of this file." 7612
fi

SOLUTION=$("${CDAF_CORE}/getProperty.sh" "$SOLUTIONROOT/CDAF.solution" "solutionName")
exitCode=$?
if [ "$exitCode" != "0" ]; then
	ERRMSG "[SOLUTION_NOT_FOUND] Read of SOLUTION from $SOLUTIONROOT/CDAF.solution failed!" $exitCode
fi
if [ -z "$SOLUTION" ]; then
	ERRMSG "[SOLUTION_NAME_NOT_SET] solutionName not found in $SOLUTIONROOT/CDAF.solution!" 1030
fi
echo "[$scriptName]   SOLUTION       : $SOLUTION (from CDAF.solution)"

propertiesList=$($AUTOMATIONROOT/remote/transform.sh "$SOLUTIONROOT/CDAF.solution")
eval $propertiesList
if [ -n "$CDAF_DELIVERY" ]; then
	environment="$CDAF_DELIVERY"
	echo "[$scriptName]   CDAF_DELIVERY  : $environment (from environment variable)"
elif [ -n "$defaultEnvironment" ]; then
	environment=$(eval "echo $defaultEnvironment")
	echo "[$scriptName]   CDAF_DELIVERY  : $environment (loaded defaultEnvironment property)"
else
	environment='DOCKER'
	echo "[$scriptName]   CDAF_DELIVERY  : $environment (not set, default applied)"
fi
CDAF_DELIVERY="$environment"

# Check for customised CI process
printf "[$scriptName]   ciProcess      : "
if [ -f "$SOLUTIONROOT/buildPackage.sh" ]; then
	cdProcess="$SOLUTIONROOT/buildPackage.sh"
	echo "$ciProcess (override)"
else
	ciProcess="$AUTOMATIONROOT/processor/buildPackage.sh"
	echo "$ciProcess (default)"
fi

# Check for customised Delivery process
printf "[$scriptName]   cdProcess      : "
if [ -f "$SOLUTIONROOT/delivery.sh" ]; then
	cdProcess="$SOLUTIONROOT/delivery.sh"
	echo "$cdProcess (override)"
else
	artifactPrefix=$("${CDAF_CORE}/getProperty.sh" "$SOLUTIONROOT/CDAF.solution" "artifactPrefix")
	if [ -z $artifactPrefix ]; then
		cdProcess="$workDirLocal/delivery.sh"
		echo "$cdProcess (default)"
	else
		cdProcess="./release.sh"
		echo "$cdProcess (due to artifactPrefix being set in $SOLUTIONROOT/CDAF.solution)"
	fi
fi

if [ "$caseinsensitive" != "cdonly" ]; then
	"$ciProcess" "$BUILDNUMBER" "$REVISION" "$ACTION"
	exitCode=$?
	if [ $exitCode -ne 0 ]; then
		ERRMSG "[CI_FAILURE] CI Failed with exit code $exitCode! $ciProcess \"$BUILDNUMBER\" \"$REVISION\" \"$ACTION\"" $exitCode
	fi
fi

# Do not process Remote and Local Tasks if the action is cionly or clean
if [ "$caseinsensitive" != "cionly" ] && [ "$caseinsensitive" != "buildonly" ] && [ "$caseinsensitive" != "packageonly" ] && [ "$caseinsensitive" != "clean" ]; then

	# If running in VirtualBox on windows, bit changes can be delayed
	if [ ! -x $cdProcess ]; then
		sleep 1
	fi

	# Match entry.sh: CDAF_DELIVERY is an unquoted delivery argument list, with balanced quoting.
	deliveryArgs=()
	eval "deliveryArgs=($CDAF_DELIVERY)"
	if [ -n "$RELEASE" ]; then
		deliveryArgs[1]="$RELEASE"
	fi
	if [ -n "$OPT_ARG" ]; then
		deliveryArgs[2]="$OPT_ARG"
	fi

	$cdProcess "${deliveryArgs[@]}"
	exitCode=$?
	if [ $exitCode -ne 0 ]; then
		ERRMSG "[CD_FAILURE] CD Failed with exit code $exitCode! $cdProcess \"${deliveryArgs[*]}\"" $exitCode
	fi
fi

echo
echo "[$scriptName] ------------------"
echo "[$scriptName] Emulation Complete"
echo "[$scriptName] ------------------"
echo
