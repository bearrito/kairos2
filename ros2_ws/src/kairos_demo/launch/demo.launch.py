from launch import LaunchDescription
from launch_ros.actions import Node


def generate_launch_description():
    return LaunchDescription([
        Node(package='kairos_demo', executable='talker', output='screen'),
        Node(package='kairos_demo', executable='listener', output='screen'),
    ])
