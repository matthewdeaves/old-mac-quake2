# shellcheck shell=bash
# ssh-opts.sh - source me: the one SSH option list every script here uses (never prompt, never hang).
# shellcheck disable=SC2034  # read by the scripts that source this
SSH_OPTS="-o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=15 -o ServerAliveCountMax=4"
