# DOCKER-VERSION 1.2.0
# Allow override of image as environment variable
ARG CONTAINER_IMAGE=docker.io/cdaf/linux:latest
FROM ${CONTAINER_IMAGE}

ARG BUILD_EXAMPLE=default-should-not-be-used
ENV BUILD_EXAMPLE=${BUILD_EXAMPLE}
RUN if [ "${BUILD_EXAMPLE}" != 'an-example-value' ]; then echo "BUILD_EXAMPLE failed to load correctly!"; exit 1; fi

# Perform any custom provisioning steps here
# Install CDAF Provisioning helpers
RUN curl -s https://raw.githubusercontent.com/cdaf/linux/master/provisioning.sh | bash -s -- '/opt/provisioning'

CMD ["sleep", "infinity"]
