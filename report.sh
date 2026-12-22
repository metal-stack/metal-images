#!/usr/bin/env bash

set -e

# creates a PDF report from the result of the CIS benchmark, which is written by test.sh
# the report is stored next to the image, so it gets uploaded and released together with it
# example:
# OS_NAME=debian SEMVER_MAJOR_MINOR=13 ./report.sh

readonly TYPST_IMAGE="ghcr.io/typst/typst:0.15.1"
readonly TARGET_PATH="images${OUTPUT_FOLDER}/${OS_NAME}/${SEMVER_MAJOR_MINOR}"
readonly IMAGE="${TARGET_PATH}/img.tar.lz4"

# the image is only exported if the tests were successful
CHECKSUM="image was not exported"
if [ -f "${IMAGE}" ]; then
  CHECKSUM=$(sha256sum "${IMAGE}" | cut -d ' ' -f 1)
fi

PROPERTIES="image: ghcr.io/metal-stack/${OS_NAME}:${SEMVER_MAJOR_MINOR}${SEMVER_PATCH}
img.tar.lz4 (sha256): ${CHECKSUM}"
if [ -n "${GITHUB_RUN_ID}" ]; then
  PROPERTIES+="
commit: ${GITHUB_SHA} (${GITHUB_REF})
workflow run: ${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}/attempts/${GITHUB_RUN_ATTEMPT}"
fi

# only mount what is needed, the workspace of the CI job contains credentials
docker run --rm \
  --user "$(id -u):$(id -g)" \
  --network none \
  --volume "${PWD}/test/cis-report.typ:/work/cis-report.typ:ro" \
  --volume "${PWD}/${TARGET_PATH}:/work/image" \
  "${TYPST_IMAGE}" compile \
  --root /work \
  --ignore-system-fonts \
  --pdf-standard a-2b \
  --input "title=${OS_NAME} ${SEMVER_MAJOR_MINOR}${SEMVER_PATCH}" \
  --input "created=$(date -u +%FT%TZ)" \
  --input "audit=/image/cis-audit.log" \
  --input "properties=${PROPERTIES}" \
  /work/cis-report.typ /work/image/cis-report.pdf

echo "created ${TARGET_PATH}/cis-report.pdf"
