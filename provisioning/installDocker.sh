#!/usr/bin/env bash

# Install Docker with defaults (buildx, no Compose)
# curl -s https://raw.githubusercontent.com/cdaf/linux/refs/heads/master/provisioning/installDocker.sh | bash -

# Optional positional arguments: install, startDaemon, Compose version, skipPermit, buildx.
# Named forms: -install, -startDaemon, -version (or -compose), -skipPermit, -buildx;
# each also accepts a --long form. Use --help for defaults and mixing rules.
# curl -s https://raw.githubusercontent.com/cdaf/linux/refs/heads/master/provisioning/installDocker.sh | bash -s -- -version latest
# curl -s https://raw.githubusercontent.com/cdaf/linux/refs/heads/master/provisioning/installDocker.sh | bash -s -- canon no 2.26.1 yes

function executeRetry {
	counter=1
	max=5
	success='no'
	while [ "$success" != 'yes' ]; do
		echo "[$scriptName][$counter] $1"
		eval "$1"
		exitCode=$?
		# Check execution normal, anything other than 0 is an exception
		if [ "$exitCode" != "0" ]; then
			counter=$((counter + 1))
			if [ "$counter" -le "$max" ]; then
				echo "[$scriptName] Failed with exit code ${exitCode}! Retrying $counter of ${max} after 20 second pause ..."
				sleep 20
			else
				echo "[$scriptName] Failed with exit code ${exitCode}! Max retries (${max}) reached."
				exit $exitCode
			fi					 
		else
			success='yes'
		fi
	done
}

function executeIgnore {
	echo "[$scriptName] $1"
	eval "$1"
	exitCode=$?
	# Check execution normal, warn if exception but do not fail
	if [ "$exitCode" != "0" ]; then
		echo "$0 : Warning: Returned $exitCode continuing ..."
	fi
	return $exitCode
}

scriptName='installDocker.sh'

function showHelp {
	printf '%s\n' \
		"Usage: $scriptName [install] [startDaemon] [compose version] [skipPermit] [buildx] [options]" \
		"  -install, --install VALUE          canon (default), latest, or binary media path" \
		"  -startDaemon, --startDaemon yes|no Start binary daemon (default: no)" \
		"  -version, --version, -compose, --compose VALUE" \
		"                                      Compose version, latest, or empty to skip (default: skip)" \
		"  -skipPermit, --skipPermit yes|no   Skip granting Docker access (default: no for non-root; root skips by default)" \
		"  -buildx, --buildx yes|no           Install the buildx plugin with a repository install (default: yes)" \
		"  -help, --help, -h                  Show this help" \
		"Named options reserve their slots regardless of order; positional values fill remaining" \
		"slots in the order above. Duplicate named options and excess arguments are errors." \
		"An empty positional value selects the default for its slot."
}

values=('' '' '' '' '')
supplied=('no' 'no' 'no' 'no' 'no')
positionals=()
while [ "$#" -gt 0 ]; do
	case "$1" in
		-help|--help|-h)
			showHelp
			exit 0
			;;
		-install|--install|-startDaemon|--startDaemon|-version|--version|-compose|--compose|-skipPermit|--skipPermit|-buildx|--buildx)
			option=$1
			case "$option" in
				-install|--install) slot=0 ;;
				-startDaemon|--startDaemon) slot=1 ;;
				-version|--version|-compose|--compose) slot=2 ;;
				-skipPermit|--skipPermit) slot=3 ;;
				-buildx|--buildx) slot=4 ;;
			esac
			if [ "${supplied[$slot]}" == 'yes' ]; then
				echo "[$scriptName] Duplicate option: $option" >&2
				exit 1
			fi
			if [ "$#" -lt 2 ] || [[ "$2" == -* ]] || { [ "$slot" -ne 2 ] && [ -z "$2" ]; }; then
				echo "[$scriptName] $option requires a value." >&2
				exit 1
			fi
			values[$slot]=$2
			supplied[$slot]='yes'
			shift 2
			;;
		-*)
			echo "[$scriptName] Unknown parameter: $1" >&2
			exit 1
			;;
		*)
			positionals+=("$1")
			shift
			;;
	esac
done

slot=0
for value in "${positionals[@]}"; do
	while [ "$slot" -lt 5 ] && [ "${supplied[$slot]}" == 'yes' ]; do
		slot=$((slot + 1))
	done
	if [ "$slot" -ge 5 ]; then
		echo "[$scriptName] Unexpected argument: $value" >&2
		exit 1
	fi
	values[$slot]=$value
	supplied[$slot]='yes'
	slot=$((slot + 1))
done

install=${values[0]:-canon}
startDaemon=${values[1]:-no}
version=${values[2]}
skipPermit=${values[3]}
buildx=${values[4]:-yes}
if [ "$startDaemon" != 'yes' ] && [ "$startDaemon" != 'no' ]; then
	echo "[$scriptName] startDaemon expects yes or no." >&2
	exit 1
fi
if [ -n "$skipPermit" ] && [ "$skipPermit" != 'yes' ] && [ "$skipPermit" != 'no' ]; then
	echo "[$scriptName] skipPermit expects yes or no." >&2
	exit 1
fi
if [ "$buildx" != 'yes' ] && [ "$buildx" != 'no' ]; then
	echo "[$scriptName] buildx expects yes or no." >&2
	exit 1
fi

# Resolve and validate Compose before any installer side effects.
versionPattern='^[0-9]+(\.[0-9]+)+([.-][0-9A-Za-z]+)*$'
if [ "$version" == 'latest' ]; then
	if ! release=$(curl -fsSL https://api.github.com/repos/docker/compose/releases/latest); then
		echo "[$scriptName] Failed to look up the latest Compose release." >&2
		exit 1
	fi
	tagPattern='"tag_name"[[:space:]]*:[[:space:]]*"(v[0-9]+(\.[0-9]+)+([.-][0-9A-Za-z]+)*)"'
	if [[ ! "$release" =~ $tagPattern ]]; then
		echo "[$scriptName] Latest Compose release has a missing or malformed tag." >&2
		exit 1
	fi
	version=${BASH_REMATCH[1]#v}
elif [ -n "$version" ] && [[ ! "$version" =~ $versionPattern ]]; then
	echo "[$scriptName] Invalid Compose version: $version" >&2
	exit 1
fi

echo "[$scriptName] --- start ---"
echo "[$scriptName]   install      : $install (canon, latest or a path to binary)"
echo "[$scriptName]   startDaemon  : $startDaemon (only applied to binary install)"
echo "[$scriptName]   compose      : ${version:-not requested}"
echo "[$scriptName]   buildx       : $buildx (only applied to repository install)"

if [ $(whoami) != 'root' ];then
	elevate='sudo'
	echo "[$scriptName]   whoami       : $(whoami)"
	if [ -z "$skipPermit" ]; then
		skipPermit='no'
		echo "[$scriptName]   skipPermit   : ${skipPermit} (default)"
	else
		echo "[$scriptName]   skipPermit   : ${skipPermit}"
	fi
else
	echo "[$scriptName]   whoami       : $(whoami) (elevation not required)"
fi

echo
test="`yum --version 2>&1`"
if [[ "$test" == *"not found"* ]]; then
	echo "[$scriptName] yum not found, assuming Debian/Ubuntu, using apt-get"
else
	fedora='yes'
	centos=$(cat /etc/redhat-release | grep CentOS)
	if [ -z "$centos" ]; then
		echo "[$scriptName] Red Hat Enterprise Linux"
	else
		echo "[$scriptName] CentOS Linux"
	fi
fi

check='yes'
if [ "$install" != 'canon' ] && [ "$install" != 'latest' ]; then # Install from binary media

	package=$(ls -1 $install/docker*.tgz)
	if [ ! -z "$package" ]; then
		# When running under vagranT, cannot extract from the replicated file share, so copy to 
		# local file system, then extract
		executeRetry "${elevate} cp $install/docker-latest.tgz /tmp"
		executeRetry 'cd /tmp'
		executeRetry 'tar -xvzf docker-latest.tgz'
		executeRetry "${elevate} mv docker/* /usr/bin/"
		
		# When running under vagrant have found issues with starting daemon in provisioning mode
		# i.e. cannot connect to docker, even when user is a member of the docker group			
		if [ "$startDaemon" == 'yes' ] ; then
			executeRetry "${elevate} docker daemon &"
		else
			check='no'
		fi
	else
		echo "[$scriptName] media directory supplied, but no docker zip file found, switching to canonical install..."
		install='canon'
	fi
fi

# If not binary install, or binary not found, install via repos 
if [ -z "$package" ]; then

	if [ "$fedora" ]; then

		if [ -f '/etc/centos-release' ]; then
			read -r -a array <<< $(cat /etc/centos-release)
			echo "[$scriptName]   Version  : ${array[5]}"
		else
			if [ -f '/etc/redhat-release' ]; then
				read -r -a array <<< $(cat /etc/redhat-release)
				echo "[$scriptName]   Version  : ${array[5]}"
			else
				echo "[$scriptName] Unknown Fedora distribution! Exiting"
				exit 4432
			fi
		fi
		IFS='.' read -r -a array <<< "${array[5]}"
		fVersion=$(echo "${array[0]}")

		if [ -z "$centos" ]; then # Red Hat Enterprise Linux (RHEL)
		    install='latest'
			echo; echo "[$scriptName] For RHEL, only $install supported"
		    executeIgnore "${elevate} subscription-manager repos --enable=rhel-${fVersion}-server-extras-rpms" # Ignore if already installed
		fi

		if [ "$install" == 'canon' ]; then

			echo "[$scriptName] Install Canonical docker.io ($install)"
			if [ "${elevate}" ]; then
				echo "[$scriptName] ${elevate} yum check-update (note: a normal exit code is non zero)"
				sudo yum check-update
			else
				echo "[$scriptName] yum check-update (note: a normal exit code is non zero)"
				yum check-update
			fi
			executeRetry "${elevate} yum install -y docker"
			if [ "$buildx" == 'yes' ]; then
				echo "[$scriptName] buildx is not packaged with the distribution docker, use install latest for docker-buildx-plugin"
			fi
			executeRetry "${elevate} systemctl enable docker.service"
			executeRetry "${elevate} systemctl start docker.service"
			executeRetry "${elevate} systemctl status docker.service --no-pager"

		else
			executeRetry "${elevate} yum install -y yum-utils device-mapper-persistent-data lvm2"
			executeRetry "${elevate} yum-config-manager --add-repo https://download.docker.com/linux/centos/docker-ce.repo"
			executeRetry "${elevate} yum install -y --nobest docker-ce"
			if [ "$buildx" == 'yes' ]; then
				executeRetry "${elevate} yum install -y docker-buildx-plugin"
			fi
			executeRetry "${elevate} service docker start"
			executeRetry "systemctl --no-pager status docker"
		fi
		
	else # Debian

		echo
		echo "[$scriptName] Check that APT is available"
		dailyUpdate=$(ps -ef | grep  /usr/lib/apt/apt.systemd.daily | grep -v grep)
		if [ ! -z "${dailyUpdate}" ]; then
			echo
			echo "[$scriptName] ${dailyUpdate}"
			IFS=' ' read -ra ADDR <<< $dailyUpdate
			echo
			executeRetry "${elevate} kill -9 ${ADDR[1]}"
			executeRetry "sleep 5"
		fi

		if [ "$install" == 'canon' ]; then

			echo "[$scriptName] Install Ubuntu Canonical docker.io ($install)"
			executeRetry "${elevate} apt-get update"
			executeRetry "${elevate} apt-get install -y docker.io"
			if [ "$buildx" == 'yes' ]; then
				# Separate package from docker.io; not in every release, so warn rather than fail
				executeIgnore "${elevate} apt-get install -y docker-buildx"
			fi

		else # latest

			echo "[$scriptName] Install Latest Community Edition for Ubuntu"
			executeIgnore "${elevate} apt-get -y remove docker*"
			executeIgnore "${elevate} apt-get purge -y docker-engine docker docker.io docker-ce"
			executeIgnore "${elevate} apt-get autoremove -y --purge docker-engine docker docker.io docker-ce"
			executeRetry "${elevate} apt-get update"
			executeRetry "${elevate} apt-get install -y apt-transport-https ca-certificates curl software-properties-common"
			executeRetry "curl -fsSL https://download.docker.com/linux/ubuntu/gpg | ${elevate} apt-key add -"
			executeRetry "${elevate} apt-key fingerprint 0EBFCD88"
			executeRetry "${elevate} add-apt-repository 'deb [arch=amd64] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable'"
			executeRetry "${elevate} apt-get update"
			executeRetry "${elevate} apt-get install -y docker-ce"
			if [ "$buildx" == 'yes' ]; then
				executeRetry "${elevate} apt-get install -y docker-buildx-plugin"
			fi
			executeRetry "docker --version"
		fi
	fi
fi

if [ -n "$version" ]; then
	executeRetry "${elevate} curl -f -sL 'https://github.com/docker/compose/releases/download/v${version}/docker-compose-$(uname -s)-$(uname -m)' -o /usr/local/bin/docker-compose"
	executeRetry "${elevate} chmod +x /usr/local/bin/docker-compose"
	if [ "${version%%.*}" -ge 2 ]; then # Compose v2 and later also run as a Docker CLI plugin (docker compose)
		executeRetry "${elevate} mkdir -p /usr/local/lib/docker/cli-plugins"
		executeRetry "${elevate} ln -sf /usr/local/bin/docker-compose /usr/local/lib/docker/cli-plugins/docker-compose"
	fi
fi

if [ "$check" == 'yes' ] ; then
	echo; echo "[$scriptName] Pause for Docker to start, the list version details..."
	sleep 5
	echo
	test=$(docker --version 2>&1)
	if [[ "$test" == *"not found"* ]]; then
		echo "[$scriptName] Docker         : (not installed)"
	else
		IFS=' ' read -ra ADDR <<< $test
		IFS=',' read -ra ADDR <<< ${ADDR[2]}
		echo "[$scriptName] Docker         : ${ADDR[0]}"
	fi
	
	test=$(docker-compose --version 2>&1)
	if [ $? -eq 0 ]; then
		unset IFS
		read -ra ADDR <<< $test
		echo $test | grep , > /dev/null
		if [ $? -eq 0 ]; then
			IFS=',' read -ra ADDR <<< ${ADDR[2]}
			echo "[$scriptName] docker-compose : ${ADDR[0]}"
		else
			echo "[$scriptName] docker-compose : ${test##*v}"
		fi
	fi

	test=$(docker buildx version 2>&1)
	if [ $? -eq 0 ]; then
		read -ra ADDR <<< $test
		echo "[$scriptName] buildx         : ${ADDR[1]}"
	else
		echo "[$scriptName] buildx         : (not installed)"
	fi
else
	echo "[$scriptName] Do not check docker version as binary install with \$startDaemon set to $startDaemon"
fi

if [ "$skipPermit" == 'no' ]; then
	echo "[$scriptName] Permit current user to use docker"
	# Ignore groupadd failure if it already exists
	executeRetry "${elevate} groupadd -f docker"
	executeRetry "${elevate} usermod -aG docker $USER"
	executeRetry "newgrp docker"
fi

echo ; echo "[$scriptName] --- end ---"
