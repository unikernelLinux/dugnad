#!/bin/bash

set -x

ABSINIT=`readlink -f .`
pushd ../linux
INSTALL_MOD_PATH=${ABSINIT} make -j`nproc` modules_install
popd
docker build kairos-base -t kairos-base:latest
CONTAINER=$(docker run --rm --privileged -v ${ABSINIT}:/src -v /lib/firmware:/src/firmware -d kairos-base:latest sleep infinity)
docker exec -w /src/ $CONTAINER ./set-passwd.sh
docker exec -w /src/ $CONTAINER ./buildinitrd.sh kairos-initrd $1
docker stop $CONTAINER >/dev/null 2>&1 &
rmdir firmware
rmdir lib
