#!/usr/bin/env bash
# Link strop's skills for Cursor, here and in the nested majordomo.
# Re-run after bumping strop.
# Optional: STROP_MOD=/path/to/strop checkout overrides go list. A ../strop sibling overrides both.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# Prints the skills folder in a strop tree. Versions before the move keep it in ai-copilots.
skills_in() {
	local folder
	for folder in .agents/skills ai-copilots/skills; do
		if [[ -d "$1/$folder" ]]; then
			printf '%s' "$1/$folder"
			return 0
		fi
	done
	return 1
}

if skills_in "${ROOT}/../strop" >/dev/null; then
	export STROP_MOD="$(cd "${ROOT}/../strop" && pwd)"
fi
"$ROOT/.majordomo/scripts/wire-strop-ai-copilots.sh"
MOD="${STROP_MOD:-$(cd "$ROOT/.majordomo" && go list -m -f '{{.Dir}}' github.com/behaviorengineering/strop)}"
SKILLS="$(skills_in "$MOD")" || {
	echo "no skills folder under $MOD" >&2
	exit 1
}
mkdir -p "$ROOT/.cursor/skills"
for name in strop-pipeline-pattern strop-orchestration strop-human-review inference-pace openai-batch; do
	ln -snf "$SKILLS/${name}" "$ROOT/.cursor/skills/${name}"
	test -f "$ROOT/.cursor/skills/${name}/SKILL.md"
done
echo "linked strop skills from $SKILLS"
