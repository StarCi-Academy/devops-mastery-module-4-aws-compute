#!/bin/bash
# Boot script baked into the launch template. Installs nginx and writes the
# instance hostname into the index page so you can see WHICH instance answered
# (proves the ASG spread + scale-out launched fresh instances). `stress-ng` is
# installed so a later lab step can drive CPU above the target-tracking target.
dnf install -y nginx stress-ng
echo "served-by $(hostname)" > /usr/share/nginx/html/index.html
systemctl enable --now nginx
