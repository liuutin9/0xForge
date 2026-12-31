#!/bin/sh
vcs -full64 -R +v2k -timescale=1ns/1ps -f sim_mul.f -l sim_mul.log "$@"
