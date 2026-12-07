#!/bin/bash
set -ouex pipefail
# What the skipped %post would have done: the env file may hold a token PIN.
chmod 0600 /etc/sysconfig/netbird
