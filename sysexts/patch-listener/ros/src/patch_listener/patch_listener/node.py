"""patch_listener: a ROS 2 node shipped as a Kairos sysext.

Subscribes to /chatter (published by kairos_demo's talker in the base image)
and logs each message with a tag, so it's obvious in the journal which code
handled it. The PATCH_TAG parameter lets one sysext build be told apart from
another without code changes.
"""
import rclpy
from rclpy.node import Node
from std_msgs.msg import String

VERSION = '0.1.0'


class PatchListener(Node):
    def __init__(self):
        super().__init__('patch_listener')
        self.tag = self.declare_parameter('patch_tag', f'patch v{VERSION}').value
        self.create_subscription(String, 'chatter', self.on_msg, 10)
        self.get_logger().info(f'[{self.tag}] started, listening on /chatter')

    def on_msg(self, msg):
        self.get_logger().info(f'[{self.tag}] heard: "{msg.data}"')


def main():
    rclpy.init()
    node = PatchListener()
    try:
        rclpy.spin(node)
    except (KeyboardInterrupt, rclpy.executors.ExternalShutdownException):
        pass
    finally:
        node.destroy_node()
        rclpy.try_shutdown()


if __name__ == '__main__':
    main()
