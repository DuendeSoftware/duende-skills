#!/usr/bin/env bash
set -euo pipefail

# harness-evals.sh — Helper for running evals through the agent harness (subagents)
# instead of the GitHub Models API. Mirrors the layout/format produced by run-evals.sh.
#
# Usage:
#   ./scripts/harness-evals.sh prep <iteration> [skill...]      Create per-eval inputs
#   ./scripts/harness-evals.sh finalize <iteration> <model> [skill...]   Enrich grading, write benchmark.json, remove inputs
#
# prep writes, per eval, under tests/<skill>/workspace/iteration-N/eval-<id>/:
#   prompt.md                       user message (prompt + reference files), same as run-evals.sh
#   with_skill/system.md            SKILL.md (+ sub-documents tagged on the eval)
#   with_skill/outputs/ , without_skill/outputs/   (empty; answerers write response.md)
#   assertions.json                 assertions (for graders only)
# Answerers write outputs/response.md; graders write outputs/grading.json as
#   {"assertions":[{"assertion":"...","pass":true,"rationale":"..."}]}
# finalize adds eval_id/variant/pass_count/total_count/score and builds benchmark.json.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TESTS_DIR="$REPO_ROOT/tests"; SKILLS_DIR="$REPO_ROOT/skills"
cmd="${1:-}"; iter="${2:-}"; shift 2 || true
model=""
[ "$cmd" = "finalize" ] && { model="${1:-}"; shift || true; }
skills=("$@")
if [ ${#skills[@]} -eq 0 ]; then for d in "$TESTS_DIR"/*/; do [ -f "$d/evals.json" ] && skills+=("$(basename "$d")"); done; fi

prep() {
  local s="$1" ef="$TESTS_DIR/$1/evals.json" ws="$TESTS_DIR/$1/workspace/iteration-$iter"
  local n; n=$(jq '.evals | length' "$ef")
  for i in $(seq 0 $((n-1))); do
    local id; id=$(jq -r ".evals[$i].id" "$ef"); local d="$ws/eval-$id"
    mkdir -p "$d/with_skill/outputs" "$d/without_skill/outputs"
    local msg; msg=$(jq -r ".evals[$i].prompt" "$ef")
    local fc; fc=$(jq -r ".evals[$i].files | length" "$ef")
    for fi in $(seq 0 $((fc-1))); do [ "$fc" -gt 0 ] || break
      local rel; rel=$(jq -r ".evals[$i].files[$fi]" "$ef")
      [ -f "$TESTS_DIR/$s/$rel" ] && msg="$msg

---
File: $rel
\`\`\`
$(cat "$TESTS_DIR/$s/$rel")
\`\`\`"
    done
    printf '%s\n' "$msg" > "$d/prompt.md"
    local sys; sys="You are an expert .NET and identity/security developer. Use the following skill reference to inform your response.

$(cat "$SKILLS_DIR/$s/SKILL.md")"
    for sd in $(jq -r ".evals[$i].sub_documents // [] | .[]" "$ef"); do
      sys="$sys

--- Sub-document: $sd ---

$(cat "$SKILLS_DIR/$s/docs/$sd")"
    done
    printf '%s\n' "$sys" > "$d/with_skill/system.md"
    jq ".evals[$i].assertions" "$ef" > "$d/assertions.json"
  done
  echo "prepped $s ($n evals) -> $ws"
}

finalize() {
  local s="$1" ws="$TESTS_DIR/$1/workspace/iteration-$iter" today; today=$(date +%Y-%m-%d)
  local evals="[]"
  for d in "$ws"/eval-*/; do
    local id; id=$(basename "$d" | sed 's/eval-//')
    for v in with_skill without_skill; do
      local g="$d/$v/outputs/grading.json"
      [ -f "$g" ] || { echo "MISSING $g" >&2; continue; }
      jq --argjson id "$id" --arg v "$v" '{eval_id:$id,variant:$v,assertions:.assertions,
        pass_count:([.assertions[]|select(.pass==true)]|length),total_count:(.assertions|length),
        score:(([.assertions[]|select(.pass==true)]|length) as $p|(.assertions|length) as $t|if $t>0 then $p/$t else 0 end)}' "$g" > "$g.tmp" && mv "$g.tmp" "$g"
    done
    [ -f "$d/with_skill/outputs/grading.json" ] && [ -f "$d/without_skill/outputs/grading.json" ] || continue
    local e; e=$(jq -n --argjson id "$id" --slurpfile ws "$d/with_skill/outputs/grading.json" --slurpfile wos "$d/without_skill/outputs/grading.json" '
      def st($x): {passed:$x.pass_count, failed:($x.total_count-$x.pass_count), total:$x.total_count, pass_rate:(if $x.total_count>0 then $x.pass_count/$x.total_count else 0 end)};
      {eval_id:$id, prompt_summary:null, with_skill:st($ws[0]), without_skill:st($wos[0]),
       delta:(st($ws[0]).pass_rate - st($wos[0]).pass_rate),
       without_skill_failures:[$wos[0].assertions[]|select(.pass!=true)|.assertion]}')
    evals=$(echo "$evals" | jq --argjson e "$e" '. + [$e]')
    rm -f "$d/prompt.md" "$d/assertions.json" "$d/with_skill/system.md"
  done
  echo "$evals" | jq --arg skill "$s" --argjson iter "$iter" --arg model "$model" --arg date "$today" '
    def sum(f): ([.[]|f]|add // 0);
    def rate(p;t): if t>0 then ((p/t)*100|round/100) else 0 end;
    {metadata:{skill_name:$skill,iteration:$iter,model:$model,date:$date},
     summary:{with_skill:{total_assertions:sum(.with_skill.total),passed:sum(.with_skill.passed),failed:sum(.with_skill.failed),pass_rate:rate(sum(.with_skill.passed);sum(.with_skill.total))},
              without_skill:{total_assertions:sum(.without_skill.total),passed:sum(.without_skill.passed),failed:sum(.without_skill.failed),pass_rate:rate(sum(.without_skill.passed);sum(.without_skill.total))},
              delta:{assertions_improved:(sum(.with_skill.passed)-sum(.without_skill.passed)),
                     delta_pass_rate:((((sum(.with_skill.passed)/(sum(.with_skill.total)|if .==0 then 1 else . end))-(sum(.without_skill.passed)/(sum(.without_skill.total)|if .==0 then 1 else . end)))*100)|round/100)}},
     evals:.}' > "$ws/benchmark.json"
  jq -r '"\(.metadata.skill_name): with \(.summary.with_skill.passed)/\(.summary.with_skill.total_assertions) without \(.summary.without_skill.passed)/\(.summary.without_skill.total_assertions)"' "$ws/benchmark.json"
}

for s in "${skills[@]}"; do
  case "$cmd" in prep) prep "$s";; finalize) finalize "$s";; *) echo "usage: prep|finalize"; exit 1;; esac
done
