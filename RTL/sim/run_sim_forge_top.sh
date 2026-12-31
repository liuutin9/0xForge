#!/bin/sh
vcs -full64 -R +v2k -timescale=1ns/1ps -f sim_forge_top.f -l sim_forge_top.log "$@"
