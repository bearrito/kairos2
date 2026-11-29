# Sysext: patch-listener (ROS 2 Jazzy Python node + systemd service).
#
# AuroraBoot converts ONLY THE LAST LAYER of this image into the sysext. So the
# whole /usr tree is assembled in the build stage, and the final stage is
# FROM scratch with a single COPY.
# Build with: scripts/build-sysext.sh patch-listener v0.1.0
#
# Runtime deps (rclpy, std_msgs, python3) come from the base OS image, so the
# builder must use the same ROS distro and Ubuntu release as the base (Jazzy, 24.04).

FROM ros:jazzy-ros-base AS build
WORKDIR /ws
COPY ros/src ./src
# Install at the path it will have on the robot: /usr/lib/ros_ext/patch_listener
RUN . /opt/ros/jazzy/setup.sh \
 && colcon build --merge-install --install-base /usr/lib/ros_ext/patch_listener

COPY patch-listener-start.sh /usr/lib/ros_ext/patch_listener/patch-listener-start.sh
COPY patch-listener.service /out/usr/lib/systemd/system/patch-listener.service
# Enable the unit inside the sysext itself (under /usr, so it comes and goes with the sysext).
RUN mkdir -p /out/usr/lib/ros_ext /out/usr/lib/systemd/system/multi-user.target.wants \
 && cp -a /usr/lib/ros_ext/patch_listener /out/usr/lib/ros_ext/ \
 && ln -s ../patch-listener.service /out/usr/lib/systemd/system/multi-user.target.wants/patch-listener.service

FROM scratch
COPY --from=build /out/ /
