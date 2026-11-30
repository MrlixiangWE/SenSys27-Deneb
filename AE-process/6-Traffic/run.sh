#!/bin/bash
# Experiment 6: network traffic per instance, Table 4, on its own setting (configs t4; about 1.5 hours)
# usage: bash run.sh <your-name>
# The testbed runs one job at a time: this queues the run and prints when it starts. Results: results/ae/<id>-<name>/
exec bash "${HEDICES_ROOT:-/opt/hedices}/repro/queue.sh" submit "${1:?usage: bash run.sh <your-name>}" sync table4 summary
