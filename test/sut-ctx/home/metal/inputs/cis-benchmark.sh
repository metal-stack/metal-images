#!/usr/bin/env bash

# Runs the CIS benchmark (https://github.com/ovh/debian-cis) in the test VM, started by goss.service.
# 00_create_disk.sh puts the benchmark to /opt/cis-hardening, nothing gets installed into the tested image.
#
# The result is written to cis-audit.log, which 02_run_tests_in_vm.sh copies from the disk of the VM.
# It is the input for the report created by report.sh. One entry per line:
#
#   INFO <key>: <value>            metadata of the run
#   DISABLED <check> <reason>      check is not executed, see cis-disabled.txt
#   NOTTESTABLE <check> <reason>   check cannot be evaluated in the test VM, see cis-not-testable.txt
#   ADJUSTED <check> <reason>      check runs with a changed expectation, see cis-adjusted.txt
#   NONBLOCKING <check> <reason>   check does not fail the test, see cis-nonblocking.txt
#   OK|KO <check> <messages>       result of a check
#   AUDIT_SUMMARY ...              summary of the benchmark

set -euo pipefail

# 02_run_tests_in_vm.sh waits for the exit code on the console and reads the disk afterwards
trap 'rc=$?; sync; echo "CIS_EXIT_CODE=${rc}"' EXIT

INPUTS="$(cd "$(dirname "$0")" && pwd)"
CIS_DIR=/opt/cis-hardening
RESULT="${CIS_DIR}/cis-audit.log"

# apt only writes this log because the benchmark simulates an upgrade, it would be reported by the check for log permissions
APT_CONFIG="$(mktemp)"
echo 'Dir::Log::Planner "/dev/null";' > "${APT_CONFIG}"
export APT_CONFIG

# The VM is booted with a test kernel (see 01_start_vm.sh), but a deployed machine runs the kernel of the image.
# The benchmark only looks at the running kernel, these wrappers let it check the modules of the image instead.
# It sets its own PATH, which starts with /usr/local/sbin.
VM_KERNEL="$(uname -r)"
IMAGE_KERNEL="$(find /lib/modules -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort -V | tail -n1)"
[ -n "${IMAGE_KERNEL}" ] || { echo "the image does not contain a kernel"; exit 2; }

wrap () {
  printf '#!/bin/sh\n%s\n' "$2" > "/usr/local/sbin/$1"
  chmod 755 "/usr/local/sbin/$1"
}
wrap uname "[ \"\$*\" = -r ] && echo ${IMAGE_KERNEL} || exec /usr/bin/uname \"\$@\""
wrap modprobe "exec /usr/sbin/modprobe -S ${IMAGE_KERNEL} \"\$@\""
# no module is loaded, but the benchmark expects at least the header if the kernel supports modules
wrap lsmod 'echo "Module                  Size  Used by"'

cd "${CIS_DIR}"
cp debian/default /etc/default/cis-hardening

hardening () {
  # debian-cis does not officially support debian 13 yet
  bin/hardening.sh --allow-unsupported-distribution "$@"
}

# calls the given function with the arguments <check> <settings> <reason> for every check listed in a file
for_each_check () {
  local file="$1" callback="$2" line rest pattern settings reason scripts script
  while IFS= read -r line; do
    rest="${line%%#*}"
    [ -n "${rest//[[:space:]]/}" ] || continue
    reason="$(sed -E 's/^[^#]*#?[[:space:]]*//' <<< "${line}")"
    read -r pattern settings <<< "${rest}"

    # an entry without a matching check is outdated or has a typo
    scripts="$(compgen -G "bin/hardening/${pattern}.sh")" || { echo "no check matches ${pattern} in ${file}"; exit 2; }
    for script in ${scripts}; do
      "${callback}" "$(basename "${script}" .sh)" "${settings}" "${reason}"
    done
  done < "${INPUTS}/${file}"
}

# shellcheck disable=SC2329
disable () {
  sed -i -E "s/^status=.+/status=disabled/" "etc/conf.d/$1.cfg"
  echo "DISABLED $1 $3" >> "${RESULT}"
}

not_testable () {
  sed -i -E "s/^status=.+/status=disabled/" "etc/conf.d/$1.cfg"
  echo "NOTTESTABLE $1 $3" >> "${RESULT}"
}

# shellcheck disable=SC2329
adjust () {
  # the config is sourced by the check, so the last assignment wins
  echo "$2" >> "etc/conf.d/$1.cfg"
  echo "ADJUSTED $1 $3" >> "${RESULT}"
}

NONBLOCKING=()
# shellcheck disable=SC2329
nonblocking () {
  NONBLOCKING+=("$1")
  echo "NONBLOCKING $1 $3" >> "${RESULT}"
}

{
  # shellcheck disable=SC1091
  echo "INFO os: $(. /etc/os-release && echo "${PRETTY_NAME}") ($(cat /etc/debian_version))"
  echo "INFO kernel: ${IMAGE_KERNEL} (test VM: ${VM_KERNEL})"
  echo "INFO benchmark: ovh/debian-cis ${CIS_VERSION}"
  echo "INFO started: $(date -u +%FT%TZ)"
} > "${RESULT}"

hardening --create-config-files-only > /dev/null
for_each_check cis-disabled.txt disable
for_each_check cis-not-testable.txt not_testable
# other architectures do not report x86 features, for example if the image is emulated.
# On x86 the check is executed and fails if the feature is missing.
grep -q '^flags' /proc/cpuinfo || not_testable 1.6.1_enable_nx_support "" "the test did not run on an x86 CPU"
for_each_check cis-adjusted.txt adjust
for_each_check cis-nonblocking.txt nonblocking

duplicates="$(sed -n -E 's/^(DISABLED|NOTTESTABLE) ([^ ]+) .*/\2/p' "${RESULT}" | sort | uniq -d)"
[ -z "${duplicates}" ] || { echo "disabled and not testable at the same time: ${duplicates//$'\n'/ }"; exit 2; }

hardening --audit --batch | { grep -E '^(OK|KO|AUDIT_SUMMARY) ' || true; } >> "${RESULT}"
echo "INFO finished: $(date -u +%FT%TZ)" >> "${RESULT}"

# do not trust an incomplete run
expected="$(sed -n -E 's/^AUDIT_SUMMARY .*RUN_CHECKS:([0-9]+).*/\1/p' "${RESULT}")"
actual="$(grep -cE '^(OK|KO) ' "${RESULT}" || true)"
if [ -z "${expected}" ] || [ "${actual}" -eq 0 ] || [ "${expected}" -ne "${actual}" ]; then
  echo "CIS benchmark is incomplete, expected ${expected:-unknown} results, got ${actual}"
  exit 2
fi

grep '^AUDIT_SUMMARY ' "${RESULT}"

rc=0
while read -r check messages; do
  if [[ " ${NONBLOCKING[*]} " == *" ${check} "* ]]; then
    echo "CIS check failed (non-blocking): ${check} ${messages:0:500}"
  else
    echo "CIS check failed: ${check} ${messages:0:500}"
    rc=1
  fi
done < <(sed -n 's/^KO //p' "${RESULT}")
exit "${rc}"
