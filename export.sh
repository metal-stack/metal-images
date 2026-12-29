#!/usr/bin/env bash
set -ex

readonly SEMVER=${SEMVER_MAJOR_MINOR}${SEMVER_PATCH}
readonly IMAGE_BASENAME=img

readonly TARGET_PATH="images${OUTPUT_FOLDER}/${OS_NAME}/${SEMVER_MAJOR_MINOR}"
readonly EXPORT_DIRECTORY="./${TARGET_PATH}"

readonly TAR="${IMAGE_BASENAME}.tar"
readonly LZ4="${IMAGE_BASENAME}.tar.lz4"
readonly MD5="${IMAGE_BASENAME}.tar.lz4.md5"
readonly PKG="packages.txt"

# export tarball with checksum from docker image and package list
cd "${EXPORT_DIRECTORY}"
# the package list is read from the tarball, this avoids pulling the image which was just pushed.
# the rootfs must not be extracted below images/ because this directory gets uploaded
ROOTFS=$(mktemp -d -p "${RUNNER_TEMP:-/tmp}")
trap 'sudo rm -rf "${ROOTFS}"' EXIT
sudo tar -xf ${TAR} -C "${ROOTFS}"
sudo env -i PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  chroot "${ROOTFS}" bash -c "${IMG_PKG_COMMAND}" > ${PKG}
lz4 -f -9 ${TAR} ${LZ4}
rm -f ${TAR}
md5sum ${LZ4} > ${MD5}

# export a list with the generated fqdn image names
# mkdir -p workdir
echo "${OS_NAME}-${SEMVER_MAJOR_MINOR}${SEMVER_PATCH}"
