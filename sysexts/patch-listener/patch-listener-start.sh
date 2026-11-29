#!/usr/bin/env bash
# Entry point for patch-listener.service. Both trees are read-only:
#   /opt/ros/jazzy                  ROS 2 runtime from the base OS image
#   /usr/lib/ros_ext/patch_listener this package, from the sysext
set -e
source /opt/ros/jazzy/setup.bash
# local_setup: add only this prefix (no build-time parent chain baked in).
source /usr/lib/ros_ext/patch_listener/local_setup.bash
exec ros2 run patch_listener patch_listener
