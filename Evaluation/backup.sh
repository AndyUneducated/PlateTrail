#!/bin/zsh
# Packs what cannot be fetched or computed again (the answers read by eye, verdicts, clip list, sorted cut-outs' labels,
# trained models) into one archive, a few hundred megabytes at most, and checks that it opens.
#
#   Evaluation/backup.sh <folder>      best a folder on another disk; the archive holds real plate numbers: never the repo
set -e
root=${0:A:h}/..; root=${root:A}; private=${PLATE_PRIVATE:-$root/TestData/private}
[[ -d $1 ]] || { print -u2 "usage: Evaluation/backup.sh <existing folder>"; exit 2 }
to=${1:A}; [[ $to/ == $root/* ]] && { print -u2 "not inside the repository"; exit 2 }
archive=$to/PlateTrail-answers-$(date +%Y-%m-%d-%H%M).tgz
cd $private
tar czf $archive answers truth truth-wall truth-road/truth.json truth-road/order.json truth-road2/truth.json truth-road2/order \
  truth-road3/truth.json truth-road3/order cfg $(ls -d *.mlmodel) $(ls out/*.py out/*.sh out/*.md out/clip-verdicts.json)
tar tzf $archive > /dev/null && ls -lh $archive | awk '{print $5, $9}'
