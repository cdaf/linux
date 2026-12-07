#!/usr/bin/env bash
scriptName='containerDeploy.sh'

function executeExpression {
	displayText="$1"
	for i in "${!maskedArgs[@]}"; do
		displayText="${displayText//"${maskedArgs[$i]}"/"${maskedText[$i]}"}"
	done
	echo "$displayText"
	eval $1
	exitCode=$?
	# Check execution normal, anything other than 0 is an exception
	if [ "$exitCode" != "0" ]; then
		echo "[$scriptName] Exception! $EXECUTABLESCRIPT returned $exitCode"
		exit $exitCode
	fi
}

# Display value for masked variables, SHA-256 uppercase hexadecimal prefix and suffix
function maskValue {
	hash=$(echo -n "$1" | sha256sum | tr '[:lower:]' '[:upper:]')
	echo "[${hash:0:4}****${hash:60:4}]"
}

echo; echo "[$scriptName] +-------------------------+"
echo "[$scriptName] | Process Container Tasks |"
echo "[$scriptName] +-------------------------+"
TARGET=$1
if [ -z "$TARGET" ]; then
	echo "$scriptName TARGET Argument not passed. HALT!"
	exit 1341
else
	echo "[$scriptName]   TARGET                 : $TARGET"
fi

if [ -z "$2" ]; then
	echo "$scriptName RELEASE Number not passed. HALT!"
	exit 1342
else
	export RELEASE=$2
	echo "[$scriptName]   RELEASE                : $RELEASE"
fi

SOLUTION=$3
if [ -z "$SOLUTION" ]; then
	echo "[$scriptName] Solution Name not supplied. HALT!"
	exit 1343
else
	echo "[$scriptName]   SOLUTION               : $SOLUTION"
fi

BUILDNUMBER=$4
if [ -z "$BUILDNUMBER" ]; then
	echo "$scriptName Build Number not passed. HALT!"
	exit 1344
else
	echo "[$scriptName]   BUILDNUMBER            : $BUILDNUMBER"
fi

id=$5
if [ -z "$id" ]; then
	echo "$scriptName id Number not passed. HALT!"
	exit 1345
else
	echo "[$scriptName]   id                     : $id"
fi

imageDir=$6
if [ -z "$imageDir" ]; then
	imageDir='containerDeploy'
	echo "[$scriptName]   imageDir               : $imageDir (not supplied, default set)"
else
	echo "[$scriptName]   imageDir               : $imageDir"
fi

if [ ! -z "$CDAF_DOCKER_BUILD_ARGS" ]; then
	echo "[$scriptName]   CDAF_DOCKER_BUILD_ARGS : $CDAF_DOCKER_BUILD_ARGS"
fi

echo "[$scriptName]   pwd                    : $(pwd)"
echo "[$scriptName]   WORKSPACE_ROOT         : $WORKSPACE_ROOT"

manifest="${CDAF_CORE}/manifest.txt"
if [ ! -f "$manifest" ]; then
	manifest="${SOLUTIONROOT}/CDAF.solution"
	if [ ! -f "$manifest" ]; then
		echo "[$scriptName] Properties not found in ${CDAF_CORE}/manifest.txt or ${manifest}!"
		exit 5343
	fi
fi

runtimeFiles=$("${CDAF_CORE}/getProperty.sh" "${manifest}" "runtimeFiles")

if [ -f "$imageDir" ]; then
	echo; echo "[$scriptName] Found a file instead of directory in workspace, removing $imageDir ..."
	executeExpression "rm -v '$imageDir'"
fi

# 2.6.1 Prepare the image build directory and Dockerfile
if [ -d "$imageDir" ]; then

	# 2.7.1 Copy the declared list of files into build root
	echo; echo "[$scriptName] Load files from runtimeFiles property"; echo
	for fileName in $runtimeFiles; do
		fileName=$(eval "echo $fileName")
		executeExpression "cp -v '$fileName' '$imageDir'"
	done
	echo

else
	echo; echo "[$scriptName] $imageDir does not exist, creating ${imageDir}, with default Dockerfile"; echo
	executeExpression "mkdir -pv ${imageDir}"

	# 2.7.1 Copy the declared list of files into build root
	echo; echo "[$scriptName] Load files from runtimeFiles property"; echo
	for fileName in $runtimeFiles; do
		fileName=$(eval "echo $fileName")
		executeExpression "cp -v '$fileName' '$imageDir'"
	done
	echo

# Cannot indent heredoc
(
cat <<-EOF
FROM ${CONTAINER_IMAGE}

# Copy solution, provision and then build
WORKDIR /solution

# Prepare for non-root deploy
ARG userName
ARG userID
RUN user=\$(id -nu \$userID 2>/dev/null || exit 0) ; \\
	if [ ! -z "\$user" ]; then \\
		userdel -f \$user ; \\
	fi ;  \\
	adduser \$userName --uid \$userID --disabled-password --gecos ""

# Import CDAF package into immutable machine
COPY properties/* /solution/deploy/
WORKDIR /solution/deploy
ADD deploy.tar.gz .

RUN chown \$userName -R /solution/deploy
USER \$userName
EOF
) | tee $imageDir/Dockerfile

	# 2.7.1 Copy the declared list of files into build root
	echo; echo "[$scriptName] Load files from runtimeFiles property"; echo
	for fileName in $runtimeFiles; do
		fileName=${fileName##*/}
		echo "COPY $fileName /solution/deploy/"
		echo "COPY $fileName /solution/deploy/" >> $imageDir/Dockerfile
	done
	echo

	echo "# Unlike containerBuild the workspace is not volume mounted, this replicates what the remote deploy process does leaving the image ready to run"
	echo "# Unlike containerBuild the workspace is not volume mounted, this replicates what the remote deploy process does leaving the image ready to run" >> $imageDir/Dockerfile
	echo 'CMD ["./deploy.sh", "${ENVIRONMENT}"]'
	echo 'CMD ["./deploy.sh", "${ENVIRONMENT}"]' >> $imageDir/Dockerfile
	echo
fi

executeExpression "cp -r propertiesForContainerTasks $imageDir/properties"
if [ -f ../${SOLUTION}-${BUILDNUMBER}.tar.gz ]; then
	executeExpression "cp ../${SOLUTION}-${BUILDNUMBER}.tar.gz $imageDir/deploy.tar.gz"
else
	echo "[$scriptName][INFO] ..\${SOLUTION}-${BUILDNUMBER}.tar.gz not found."
fi
executeExpression "cd $imageDir"

if [ "${CDAF_LOG_LEVEL}" == 'DEBUG' ]; then
	echo;echo "[$scriptName] Remove any remaining deploy containers from previous (failed) deployments"
fi
id=$(echo "${id}" | tr '[:upper:]' '[:lower:]') # docker image names must be lowercase

executeExpression "'${CDAF_CORE}/dockerRun.sh' ${id}"
export CDAF_CD_ENVIRONMENT="$ENVIRONMENT"
executeExpression "'${CDAF_CORE}/dockerBuild.sh' ${id} ${BUILDNUMBER} no $(whoami) $(id -u) $CDAF_DOCKER_BUILD_ARGS"

# Map run environment variables without prefix
for envVar in $(env | grep CDAF_CD_); do
	envVar=$(echo ${envVar//CDAF_CD_})
	buildCommand+=" --env '${envVar}'"
done

# Map run environment variables without solution specific prefix
prefix=$(echo "${SOLUTION//-/_}" | tr '[:lower:]' '[:upper:]') # Environment Variables are uppercase by convention
for envVar in $(env | grep "CDAF_${prefix}_CD_"); do
	envVar=$(echo ${envVar//CDAF_${prefix}_CD_})
	buildCommand+=" --env '${envVar}'"
done

# 3.1.0.c Map masked environment variables without prefix, values are not logged
# 3.1.0.d Include solution specific masked environment variables
for maskPrefix in CDAF_CDM_ "CDAF_${prefix}_CDM_"; do
	for envVar in $(env | grep "^${maskPrefix}"); do
		envVar=${envVar#${maskPrefix}}
		buildCommand+=" --env '${envVar}'"
		maskedArgs+=("--env '${envVar}'")
		maskedText+=("--env '${envVar%%=*}=$(maskValue "${envVar#*=}")'")
	done
done

# 2.8.2 Use the complete contents of run options environment variables without manipulation
for runOpt in $(env | grep CDAF_OPT_); do
	buildCommand+=" $(echo ${runOpt#*=})"
done

if [ ! -z "$CDAF_DOCKER_RUN_ARGS" ]; then
	echo "[$scriptName]   CDAF_DOCKER_RUN_ARGS : $CDAF_DOCKER_RUN_ARGS"
	buildCommand+=" $CDAF_DOCKER_RUN_ARGS"
fi

# If a build number is not passed, use the CDAF emulator
executeExpression "export MSYS_NO_PATHCONV=1"
if [ -z "$HOME" ] || [[ $CDAF_HOME_MOUNT == 'no' ]]; then
	echo "[$scriptName] \$CDAF_HOME_MOUNT = $CDAF_HOME_MOUNT"
	echo "[$scriptName] \$HOME            = $HOME"
	executeExpression "docker run --tty ${buildCommand} --label cdaf.${id}.container.instance=${BUILDNUMBER} --name ${id} ${id}:${BUILDNUMBER} ./deploy.sh '${TARGET}' '.' '${RELEASE}' '${OPT_ARG}'"
else
	executeExpression "docker run --tty --user $(id -u) --volume '${HOME}:/solution/home' ${buildCommand} --label cdaf.${id}.container.instance=${BUILDNUMBER} --name ${id} ${id}:${BUILDNUMBER} ./deploy.sh '${TARGET}' '.' '${RELEASE}' '${OPT_ARG}'"
fi

echo; echo "[$scriptName] Shutdown containers based on '${id}'"; echo
executeExpression "'${CDAF_CORE}/dockerRun.sh' ${id}"

runtimeRetain=$("${CDAF_CORE}/getProperty.sh" "${manifest}" "runtimeRetain")
if [ "$runtimeRetain" == 'yes' ]; then
	echo; echo "[$scriptName] runtimeRetain = '${runtimeRetain}', no image clean performed for '${id}:${BUILDNUMBER}'"
else
	echo; echo "[$scriptName] Clean images based on '${id}:${BUILDNUMBER}'"; echo
	executeExpression "'${CDAF_CORE}/dockerClean.sh' ${id} ${BUILDNUMBER}"
fi

echo; echo "[$scriptName] --- end ---"; echo
