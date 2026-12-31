#!/bin/sh
vcs -full64 -R +v2k -timescale=1ns/1ps -f sim_addsub.f -l sim_addsub.log "$@"
