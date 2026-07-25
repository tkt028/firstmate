#!/usr/bin/env bash
# fm-crew-settings-lib.sh - the single owner of the .claude/settings.local.json
# firstmate writes into a claude crewmate's worktree.
#
# The file carries two independent guarantees that MUST ride in the same JSON
# document, because it is written once by a single redirect: a second writer
# would truncate whatever the first one put there.
#
#   1. The turn-end Stop hook. Touching the turn-end file is how a claude
#      crewmate tells the watcher its turn ended; losing it blinds supervision.
#   2. The merge block. A crewmate launches with --dangerously-skip-permissions,
#      so allow/deny rules it could simply bypass are not the control here;
#      permissions.ask is, because an unattended crewmate has no approver and an
#      "ask" it cannot answer is a stop. The crewmate can still push its branch
#      and open a PR - those verbs are deliberately not gated. Landing is the
#      captain's, per AGENTS.md section 1's never-merge-without-explicit-word
#      boundary.
#
# Rule syntax is Claude Code's, and it is strict: ":*" means prefix match and is
# only legal at the very END of the pattern. Anywhere else the rule is not a
# soft warning - Claude Code reports it as invalid and SKIPS it, so a malformed
# rule silently removes the very protection it was written to add while also
# stopping every fresh spawn on a blocking settings dialog. Use a bare "*" for
# wildcard matching in the middle of a pattern.
#
# The gh api rules are matched against the whole command line, so they stay
# narrow on purpose: they name the merge ENDPOINTS rather than gating "gh api"
# wholesale, which would break the ordinary reads a crewmate needs to do its
# job. See tests/fm-crew-settings.test.sh for the enforced invariants.
#
# Rules are per-executable, because a rule is a prefix match on the literal
# argv[0] token: "Bash(gh pr merge:*)" cannot match "gh-axi pr merge". gh-axi is
# the GitHub tool the briefs hand a crewmate (AGENTS.md, bin/fm-brief.sh) and the
# one bin/fm-pr-merge.sh lands PRs with, so it needs its own rule or the most
# likely merge command is the one left open.
#
# Known residual: the REST endpoints and the inline GraphQL mergePullRequest
# mutation are covered, but a GraphQL merge whose query text never reaches the
# command line - read from a file or piped in on stdin - matches no pattern here.
# Command-line rules cannot see that, so it is out of scope by construction
# rather than by oversight; AGENTS.md section 1's captain-only landing boundary
# is what covers it.

# Print the merge-block permission rules as a JSON array.
# Kept as one canonical list so the rules and their regression test cannot drift.
fm_crew_merge_block_rules() {
  printf '%s' '["Bash(gh pr merge:*)","Bash(gh-axi pr merge:*)","Bash(gh api *pulls/*/merge*)","Bash(gh api *repos/*/merges*)","Bash(gh api graphql*mergePullRequest*)","Bash(tk-feature land:*)","Bash(tk-feature-land:*)"]'
}

# Quote a string as one literal POSIX shell word.
# The turn-end path comes from FM_HOME/FM_STATE_OVERRIDE, so it is not
# guaranteed benign: a bare '...' wrapper breaks on a path containing a quote.
fm_crew_shell_quote() {
  local s=$1 q="'" esc="'\\''"
  printf "'%s'" "${s//$q/$esc}"
}

# Escape a string for use inside a JSON double-quoted scalar.
# An unescaped quote or backslash makes the whole document invalid, and Claude
# Code then rejects the file - losing the Stop hook AND the merge block at once,
# which is the failure this library exists to prevent.
fm_crew_json_escape() {
  local s=$1
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\r'/\\r}
  s=${s//$'\t'/\\t}
  printf '%s' "$s"
}

# Print the complete settings.local.json for a claude crewmate worktree.
#   $1 - absolute path to the task's turn-end file
fm_crew_settings_local_json() {
  local turnend=$1 cmd
  cmd=$(fm_crew_json_escape "touch $(fm_crew_shell_quote "$turnend")")
  printf '%s\n' "{\"hooks\":{\"Stop\":[{\"hooks\":[{\"type\":\"command\",\"command\":\"$cmd\"}]}]},\"permissions\":{\"ask\":$(fm_crew_merge_block_rules)}}"
}
