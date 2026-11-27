from glob import glob

from setuptools import find_packages, setup

package_name = 'kairos_demo'

setup(
    name=package_name,
    version='0.1.1',
    packages=find_packages(exclude=['test']),
    data_files=[
        ('share/ament_index/resource_index/packages', ['resource/' + package_name]),
        ('share/' + package_name, ['package.xml']),
        ('share/' + package_name + '/launch', glob('launch/*.launch.py')),
    ],
    install_requires=['setuptools'],
    zip_safe=True,
    description='Minimal ROS 2 publisher/subscriber demo for Kairos images.',
    license='Apache-2.0',
    entry_points={
        'console_scripts': [
            'talker = kairos_demo.talker:main',
            'listener = kairos_demo.listener:main',
        ],
    },
)
