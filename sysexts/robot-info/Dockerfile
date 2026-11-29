# Sysext: robot-info (stand-alone static binary).
#
# AuroraBoot converts ONLY THE LAST LAYER of this image into the sysext, so the
# final stage is FROM scratch with a single COPY of the files to ship.
# Build with: scripts/build-sysext.sh robot-info v0.1.0

FROM golang:1.25-bookworm AS build
ARG VERSION=dev
WORKDIR /src
COPY go.mod main.go ./
# Static binary: no libc dependency on the base OS image.
# /usr/bin, not /usr/local/bin: Kairos does not merge /usr/local from sysexts
# (it is a persistent path), and AuroraBoot warns if files land there.
RUN CGO_ENABLED=0 go build -trimpath -ldflags "-s -w -X main.version=${VERSION}" -o /out/usr/bin/robot-info .

FROM scratch
COPY --from=build /out/ /
