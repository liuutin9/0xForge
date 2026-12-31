#!/bin/sh
vcs -full64 -R +v2k -timescale=1ns/1ps -f sim_sequencer.f -l sim_sequencer.log "$@"
