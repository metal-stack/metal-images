# handle-release

## Run locally

```bash
FILENAME=downloads.md \
REF_NAME=$(git rev-parse --abbrev-ref HEAD) \
DISTRO_VERSIONS=$'["capms-ubuntu/1.32.9", "ubuntu/26.04", "almalinux/10"]' \
go run . --dry-run
```
