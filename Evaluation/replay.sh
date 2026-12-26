#!/bin/zsh
# Replays the driving clips and the plate walls exactly as the app runs, several at a time, and scores the run.
#
#   Evaluation/replay.sh <run name> <steady|confirmedOnly|most|profile.json> [--clips tuning|fresh|wall|all] [--workers N]
#                        [--detector <mlmodel>] [--verifier <mlmodel>] [--reader <mlmodel>]
#
# Profiles to try: `plate-bench profile most > try.json`, edit, and give the file in place of the mode.
# The run lands in TestData/private/runs/<run name>; clips already there are not run again, so a stopped run can be
# started again with the same command. UNITS=cpu runs without the Neural Engine: never compare such a run with one that used it.
set -e
root=${0:A:h}/..; root=${root:A}; private=${PLATE_PRIVATE:-$root/TestData/private}
name=$1 profile=$2; shift 2 || { sed -n 2,12p $0; exit 2 }
clips=all workers=6 app=$root/App/PlateTrail
detector=$app/PlateDetector.mlmodel verifier=$app/PlateVerifier.mlmodel reader=$app/PlateReader.mlmodel
while (( $# )); do case $1 in
  --clips) clips=$2;; --workers) workers=$2;; --detector) detector=$2;; --verifier) verifier=$2;; --reader) reader=$2;;
  *) print -u2 "unknown option $1"; exit 2;; esac; shift 2; done
case $profile in steady|confirmedOnly|most) how=(--app $profile);; *) [[ -f $profile ]] || { print -u2 "no such mode or file: $profile"; exit 2 }; how=(--profile ${profile:A});; esac

swift build -c release --product plate-bench --package-path $root | tail -1
[[ -e $private/runs ]] || { mkdir -p $private/runs.noindex; ln -s runs.noindex $private/runs }   # .noindex: Spotlight would read every picture
out=$private/runs/$name; mkdir -p $out/pics $out/models $out/logs
# The tool and the models are copied once, so that a build or a new model halfway does not change the run.
[[ -x $out/plate-bench ]] || cp $root/.build/release/plate-bench $out/plate-bench
for part in detector verifier reader; do
  source=${(P)part}
  [[ -e $out/models/$part.mlmodelc ]] && continue
  if [[ $source == *.mlmodelc ]]; then cp -R $source $out/models/$part.mlmodelc
  else dir=$(mktemp -d); xcrun coremlc compile $source $dir > /dev/null; mv $dir/*.mlmodelc $out/models/$part.mlmodelc; rmdir $dir; fi
done
[[ $profile == *.json ]] && cp $profile $out/profile.json

export PLATE_COMPUTE_UNITS=${UNITS:-all}
one() {
  local set=$1 video=$2 stride=$3 clip=${${2:t}:r}
  [[ -s $out/$clip.json ]] && return 0
  for try in 1 2 3; do
    if perl -e 'alarm 2400; exec @ARGV' $out/plate-bench run $private/$video $how --stride $stride --model $out/models/detector.mlmodelc \
        --verifier $out/models/verifier.mlmodelc --reader $out/models/reader.mlmodelc --pictures $out/pics \
        --trace $out/$clip.trace.json --out $out/$clip.tmp.json > $out/logs/$clip.txt 2>&1; then
      mv $out/$clip.tmp.json $out/$clip.json; return 0
    fi
    sleep $(( try * 20 ))
  done
  print -u2 "$clip failed: $out/logs/$clip.txt"
}
# clips.tsv: set, video (under TestData/private), stride (so that about ten frames a second are read)
while IFS=$'\t' read -r set video stride; do
  [[ $set == \#* || -z $set ]] && continue
  [[ $clips == all || $clips == $set ]] || continue
  while (( ${#jobstates} >= workers )); do sleep 0.3; done
  one $set $video $stride &
done < $private/answers/clips.tsv
wait
python3 -I $root/Evaluation/score.py $out | tee $out/score.txt
