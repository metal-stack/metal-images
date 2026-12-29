#!/usr/bin/env bash

set -e

TIMEOUT=${TIMEOUT:-900}
DISK=disk.raw
ROOTFS=./rootfs
TARGET_PATH="../images${OUTPUT_FOLDER}/${OS_NAME}/${SEMVER_MAJOR_MINOR}"

# prints the exit code the VM has written to the console, nothing if it did not show up in time
wait_for_exit_code () {
  local rc
  for _ in $(seq "${TIMEOUT}"); do
    rc=$(sed -n "s/.*$1=\([0-9][0-9]*\).*/\1/p" ./console.log | head -n1)
    if [ -n "${rc}" ]; then
      echo "${rc}"
      return
    fi
    sleep 1
  done
}

echo "wait for the machine test, it is run by goss.service in the VM"
goss_rc=$(wait_for_exit_code GOSS_EXIT_CODE)

cis_rc=""
if [ -n "${CIS_VERSION}" ] && [ -n "${goss_rc}" ]; then
  echo "wait for the CIS benchmark, it is run by goss.service after the goss tests"
  cis_rc=$(wait_for_exit_code CIS_EXIT_CODE)
fi

echo "console output of the VM"
cat ./console.log

echo "Terminating cloud-hypervisor processes"
killall --wait cloud-hypervisor
rm -f ./my.sock

if [ -n "${cis_rc}" ]; then
  echo "Copy the result of the CIS benchmark from the disk of the VM"
  mount -o loop "${DISK}" "${ROOTFS}"
  cp "${ROOTFS}/opt/cis-hardening/cis-audit.log" "${TARGET_PATH}/cis-audit.log" || true
  umount "${ROOTFS}"
fi

failed=0
if [ -z "${goss_rc}" ]; then
  echo "goss tests did not finish within ${TIMEOUT}s"
  failed=1
else
  echo "goss tests finished with exit code ${goss_rc}"
  [ "${goss_rc}" -eq 0 ] || failed=1
fi

if [ -n "${CIS_VERSION}" ]; then
  if [ -z "${cis_rc}" ]; then
    echo "CIS benchmark did not finish within ${TIMEOUT}s"
    failed=1
  else
    echo "CIS benchmark finished with exit code ${cis_rc}"
    [ "${cis_rc}" -eq 0 ] || failed=1
    [ -s "${TARGET_PATH}/cis-audit.log" ] || { echo "result of the CIS benchmark is missing"; failed=1; }
  fi
fi

exit "${failed}"
