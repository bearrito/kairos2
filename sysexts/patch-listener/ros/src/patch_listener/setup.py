from setuptools import find_packages, setup

package_name = 'patch_listener'

setup(
    name=package_name,
    version='0.1.0',
    packages=find_packages(exclude=['test']),
    data_files=[
        ('share/ament_index/resource_index/packages', ['resource/' + package_name]),
        ('share/' + package_name, ['package.xml']),
    ],
    install_requires=['setuptools'],
    zip_safe=True,
    description='ROS 2 node delivered to a Kairos robot as a system extension (sysext).',
    license='Apache-2.0',
    entry_points={
        'console_scripts': [
            'patch_listener = patch_listener.node:main',
        ],
    },
)
