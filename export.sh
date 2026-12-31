#!/usr/bin/env bash
set -ex

readonly SEMVER=${SEMVER_MAJOR_MINOR}${SEMVER_PATCH}
readonly DOCKER_IMAGE="ghcr.io/metal-stack/${OS_NAME}:${SEMVER}"
readonly IMAGE_BASENAME=img

readonly TARGET_PATH="images${OUTPUT_FOLDER}/${OS_NAME}/${SEMVER_MAJOR_MINOR}"
readonly EXPORT_DIRECTORY="./${TARGET_PATH}"

readonly TAR="${IMAGE_BASENAME}.tar"
readonly LZ4="${IMAGE_BASENAME}.tar.lz4"
readonly MD5="${IMAGE_BASENAME}.tar.lz4.md5"
readonly PKG="packages.txt"

# OCI artifact which contains the lz4 compressed image tarball as single layer.
# This is the format metal-hammer pulls when an image url starts with oci://.
readonly OCI_IMAGE="ghcr.io/metal-stack/os/${OS_NAME}:${SEMVER}"
readonly OCI_ARTIFACT_TYPE="application/vnd.metal-stack.os-image"
readonly OCI_LAYER_MEDIA_TYPE="application/vnd.metal-stack.os-image.tar.lz4"

# export tarball with checksum from docker image and package list
cd "${EXPORT_DIRECTORY}"
docker rmi "${DOCKER_IMAGE}" || true
docker run --rm "${DOCKER_IMAGE}" bash -c "${IMG_PKG_COMMAND}" > ${PKG}
lz4 -f -9 ${TAR} ${LZ4}
rm -f ${TAR}
md5sum ${LZ4} > ${MD5}

# push the image tarball as OCI artifact, this is done for pull requests as well
if [ "${PUSH_OCI}" == "true" ]; then
    oras push "${OCI_IMAGE}" \
        --artifact-type "${OCI_ARTIFACT_TYPE}" \
        "${LZ4}:${OCI_LAYER_MEDIA_TYPE}"
fi

# export a list with the generated fqdn image names
# mkdir -p workdir
echo "${OS_NAME}-${SEMVER_MAJOR_MINOR}${SEMVER_PATCH}"
