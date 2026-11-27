#!/usr/bin/env bash
# Entry point for the ros-demo systemd service.
set -e
source /opt/ros/jazzy/setup.bash
source /usr/lib/ros_ws/install/setup.bash
exec ros2 launch kairos_demo demo.launch.py
