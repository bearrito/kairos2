# Kairos-compatible OS image with ROS 2 Jazzy and the kairos_demo workspace.
#
#   GRUB / standard boot (default):
#     docker build -t kairos-ros2:v0.1.0 --build-arg VERSION=v0.1.0 .
#   Trusted Boot (systemd-boot + signed UKI; then package with auroraboot build-uki):
#     docker build -t kairos-ros2-tb:v0.1.0 --build-arg VERSION=v0.1.0 --build-arg TRUSTED_BOOT=true .

ARG BASE_IMAGE=ubuntu:24.04
ARG KAIROS_INIT=quay.io/kairos/kairos-init:v4.7.0

FROM ${KAIROS_INIT} AS kairos-init

# ---------------------------------------------------------------------------
# Stage 1: build the colcon workspace
# ---------------------------------------------------------------------------
FROM ros:jazzy-ros-base AS builder
# Build at the same absolute path it will live at in the final image, since
# colcon's generated setup files reference the install prefix.
WORKDIR /usr/lib/ros_ws
COPY ros2_ws/src ./src
RUN . /opt/ros/jazzy/setup.sh && colcon build --merge-install

# ---------------------------------------------------------------------------
# Stage 2: the Kairos OS image
# ---------------------------------------------------------------------------
FROM ${BASE_IMAGE}
ARG VERSION=v0.1.0
# false = GRUB, image installed to active/passive.img; true = systemd-boot + UKI.
ARG TRUSTED_BOOT=false

ENV DEBIAN_FRONTEND=noninteractive

# ROS 2 Jazzy runtime from the official apt repo.
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl gnupg locales \
 && locale-gen en_US.UTF-8 \
 && curl -fsSL https://raw.githubusercontent.com/ros/rosdistro/master/ros.key \
      -o /usr/share/keyrings/ros-archive-keyring.gpg \
 && echo "deb [signed-by=/usr/share/keyrings/ros-archive-keyring.gpg] http://packages.ros.org/ros2/ubuntu noble main" \
      > /etc/apt/sources.list.d/ros2.list \
 && apt-get update \
 && apt-get install -y --no-install-recommends ros-jazzy-ros-base \
 && rm -rf /var/lib/apt/lists/*

# Kairos bind-mounts /opt from the persistent partition, so anything the image
# ships under /opt is only copied on first boot and never refreshed by later
# upgrades. Keep ROS in the immutable /usr and leave a symlink at /opt/ros
# (the symlink target never changes, so a stale copy of it is harmless).
RUN mv /opt/ros /usr/lib/ros && ln -s /usr/lib/ros /opt/ros

# Built workspace + service. The unit and its enable-symlink live under /usr
# (not /etc/systemd, which is also persistent) so upgrades pick them up.
COPY --from=builder /usr/lib/ros_ws/install /usr/lib/ros_ws/install
COPY docker/ros-demo-start.sh /usr/lib/ros_ws/ros-demo-start.sh
COPY docker/ros-demo.service /usr/lib/systemd/system/ros-demo.service
RUN mkdir -p /usr/lib/systemd/system/multi-user.target.wants \
 && ln -s ../ros-demo.service /usr/lib/systemd/system/multi-user.target.wants/ros-demo.service

# Turn it into a Kairos image (kernel, initrd, immucore, kairos-agent, ...).
# Must run last so the initrd and /etc/kairos-release reflect the final rootfs.
RUN --mount=type=bind,from=kairos-init,src=/kairos-init,dst=/kairos-init \
    /kairos-init -l info --version "${VERSION}" --trusted "${TRUSTED_BOOT}"
