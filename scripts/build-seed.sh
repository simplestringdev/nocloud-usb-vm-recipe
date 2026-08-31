#!/bin/sh
# Builds a NoCloud cloud-init seed ISO from seed/user-data + seed/meta-data.
# This is the entire "cloud" a cloud image needs: cloud-init's NoCloud
# datasource looks for a volume literally labeled "cidata" containing
# these two files, whether that volume is a real cloud provider's
# metadata service or - as here - a disk image you built by hand with
# mkisofs. No network call, no metadata server, works fully offline.
#
# Usage: ./build-seed.sh [seed-dir] [output.iso]

set -eu

SEED_DIR=${1:-seed}
OUT=${2:-cidata.iso}

if [ ! -f "$SEED_DIR/user-data" ] || [ ! -f "$SEED_DIR/meta-data" ]; then
	echo "build-seed.sh: expected $SEED_DIR/user-data and $SEED_DIR/meta-data" >&2
	exit 1
fi

mkisofs -output "$OUT" -volid cidata -joliet -rock \
	"$SEED_DIR/user-data" "$SEED_DIR/meta-data"

echo "wrote $OUT"
