#!/bin/bash
# Experiment 5: recovery after a worker failure, Fig 13, on its own setting (configs e13; about 1 hour)
# usage: bash run.sh <your-name>
# The testbed runs one job at a time: this queues the run and prints when it starts. Results: results/ae/<id>-<name>/
exec bash "${HEDICES_ROOT:-/opt/hedices}/repro/queue.sh" submit "${1:?usage: bash run.sh <your-name>}" sync fig13 summary
