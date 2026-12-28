# metal-stack.io | metal-images

![Go version](https://img.shields.io/github/go-mod/go-version/metal-stack/metal-images)
[![Go Report Card](https://goreportcard.com/badge/github.com/metal-stack/metal-images)](https://goreportcard.com/report/github.com/metal-stack/metal-images)
[![go.dev reference](https://img.shields.io/badge/go.dev-reference-007d9c?logo=go&logoColor=white&style=flat-square)](https://pkg.go.dev/github.com/metal-stack/metal-images)
[![Build](https://github.com/metal-stack/metal-images/actions/workflows/docker.yaml/badge.svg?branch=master)](https://github.com/metal-stack/metal-images/actions)
[![Slack](https://img.shields.io/badge/slack-metal--stack-brightgreen.svg?logo=slack)](https://metal-stack.slack.com/)

This project builds officially supported operating system images that can be used for bare metal server deployments with [metal-stack](https://metal-stack.io).
Every OS image is built from a `Dockerfile`, exported to a `lz4` compressed tarball, and uploaded to [images.metal-stack.io](https://images.metal-stack.io/).

More information about the image store is available in [IMAGE_STORE.md](./IMAGE_STORE.md).

Information about our initial architectural decisions can be found in [ARCHITECTURE.md](./ARCHITECTURE.md).

## Supported Images

Currently these images are supported:

1. Debian 13
1. Ubuntu 26.04
1. Firewall 3.0-ubuntu (based on Ubuntu 26.04)
1. Nvidia (based on Debian 13)

## Unsupported Images

We also publish images that we need for special purposes but do not officially support. Use at your own risk.

1. Almalinux 10

## Building Custom Images (Out-Of-Tree)

It is fully possible to build custom operating system images and provision them through the metal-stack without directly contributing them to this repository. Please find information [in the official docs](https://metal-stack.io/docs/next/operating-systems#building-your-own-images) and in the [image builder contract](./ARCHITECTURE.md).

### GPU Support

GPU support for workers are available by using the `debian-nvidia` images. Please check our official documentation at [metal-stack.io](https://metal-stack.io/docs/gpu-workers) how to get this running on Kubernetes.

## How new images become usable in a metal-stack partition

Images are synchronized to partitions using a service called [metal-image-cache-sync](https://github.com/metal-stack/metal-image-cache-sync). This service mirrors the public operating system images to the management servers and transparently serves the metal-images within a partition.

Released images are tagged with the release date and can be accessed using the following image URL pattern:

`https://images.metal-stack.io/metal-os/20240913/debian/13/img.tar.lz4`

Images built from the master branch are accessible at an image URL like this:

`https://images.metal-stack.io/metal-os/stable/debian/13/img.tar.lz4`

For other branches, the URL pattern is as follows:

`https://images.metal-stack.io/metal-os/pull_requests/${CI_COMMIT_REF_SLUG}/debian/13/img.tar.lz4`

These URLs can be used to define an image at the `metal-api`.

### OCI images

In addition to the tarballs on `images.metal-stack.io`, every built image is published as an OCI artifact to the GitHub Container Registry. This allows the `metal-hammer` to pull an image directly from a registry using an `oci://` URL, for example:

`oci://ghcr.io/metal-stack/os/ubuntu:26.04-stable`

The artifact contains the same lz4 compressed tarball as the image store, as a single layer with media type `application/vnd.metal-stack.os-image.tar.lz4`. The tag is built from `<os>/<major.minor><patch>` like the image store directories. Artifacts are pushed for pull request builds as well, using the tag suffix `-${branch}`:

`oci://ghcr.io/metal-stack/os/ubuntu:26.04-${branch}`

When a release is published, the stable artifact is additionally tagged as `<major.minor>` and `latest`, so `oci://ghcr.io/metal-stack/os/ubuntu:26.04` refers to the latest release.

See the [metal-hammer documentation](https://github.com/metal-stack/metal-hammer#os-images) for details on how these artifacts are consumed.

## Local development and integration testing

Please also refer to our section [Build Your Own Images](https://metal-stack.io/docs/operating-systems#building-your-own-images) in our documentation to check for the contract an OS image is expected to fulfill.

Before you can start developing changes for metal-images or even introduce new operating systems, you should install the following tools:

- **docker**
- **golang**
- **kvm**: hypervisor used for integration tests
- **lz4**: to compress tarballs
- **oras**: to push images as OCI artifacts (only required when publishing)
- enable docker's [**containerd image store**](https://docs.docker.com/engine/storage/containerd/#enable-containerd-image-store-on-docker-engine)
- **[cloud-hypervisor](https://github.com/cloud-hypervisor/cloud-hypervisor)**: virtual machine monitor running on top of KVM to spin up MicroVMs for integration tests

You can build metal-images like that:

```bash
# for debian images
make debian

# for ubuntu images
make ubuntu

# for firewall images
make firewall

# for nvidia images
make nvidia

# for almalinux images
make almalinux
```

_IMPORTANT_ if you prefer the old docker build output instead of the fancy buildx rolling behind output, do the following:

```bash
BUILDKIT_PROGRESS=plain make debian
```

For integration testing the images are started as [cloud-hypervisor](https://www.cloudhypervisor.org) VMs and basic properties like interfaces to other metal-stack components, kernel parameters, internet accessibility, DNS resolution etc. are checked with [goss](https://github.com/aelsabbahy/goss) in a GitHub action workflow. Integration tests are also executed if you build an image locally.

### Debugging Image Provisioning

In some cases it may be necessary to manually figure out the commands for provisioning a machine image. To do this in a real server environment, it is possible to hook into the metal-hammer through the machine's serial console.

You can interrupt the metal-hammer at any time by sending a keyboard interrupt. The metal-hammer takes a short break before booting into the operating system kernel, which is a good time to send the interrupt.

To prevent the machine from rebooting, you should immediately issue the following command:

```bash
while true; do echo "1" > /dev/watchdog && sleep 55; done &
```

If you want to enter the operating system through `chroot`, you need to remount some file systems that were mounted by the metal-hammer during provisioning:

```bash
# the mount points also depend on the file system layout of the machine, so please only take this as an example:
mount /dev/sda2 /rootfs
mount -t vfat /dev/sda1 /rootfs/boot/efi
mount -t proc /proc /rootfs/proc
mount -t sysfs /sys /rootfs/sys
mount -t efivarfs /sys/firmware/efi/efivars /rootfs/sys/firmware/efi/efivars
mount -t devtmpfs /dev /rootfs/dev
```

Finally, you can then enter the provisioned OS image.

```bash
chroot /rootfs

# maybe you can mount further file systems here, which was not possible in the u-root environment of the metal-hammer
vgchange -ay
mount /dev/csi-lvm/varlib /var/lib/
```

Keep in mind that you are still running on the metal-hammer kernel, which is different from the kernel that will be run in the operating system after provisioning. For further information on the metal-stack machine provisioning sequence, check out our documentation at [metal-stack.io](https://metal-stack.io/docs/architecture/#Machine-Provisioning-Sequence). The kernel used by the metal-hammer is built on our own inside the [kernel repository](https://github.com/metal-stack/kernel).
