---
name: instructions-review
description: >-
  Use when the owner asks for a review or an update of the coding agent instructions: the
  AGENTS.md files, the skills in .claude/skills/ and .agents/skills/ and the settings that enforce
  them. Reviews them read-only against main first, reports findings with evidence and changes files
  only after the owner approves them.
---

# Instructions Review

The repository changes regularly, so its instructions drift from it: paths move, commands
disappear, rules contradict each other and one-off requirements stay behind. This review compares
every instruction with `main` and reports what to keep, remove, rewrite or move. The owner decides
and commits.

## Rules

- The first pass changes no file. Changes follow only for the findings that the owner approves,
  and that approval confirms the stated effect where the root `AGENTS.md` requires confirmation,
  such as for `.claude/` and `.agents/`.
- Every finding rests on a command output from this review. A claim without evidence is reported
  as not verified.
- The review reads `main` on GitHub, because the working tree can be behind it. It runs
  `git fetch -q https://github.com/pwyde/home-ops.git +main:refs/remotes/origin/main` and reads
  `<commit>` from `git rev-parse origin/main` with `git show` and `git grep`.
- A statement about the live cluster is checked with a read-only command, which never reads or
  lists Secrets.
- The report stays in the conversation, because the repository is public. A finding about a
  missing security boundary proposes a rule that states the requirement, never a text that
  describes the exposure.
- A `CLAUDE.md` or `CLAUDE.local.md` is never proposed, because Claude Code then stops reading
  `AGENTS.md`.

## Scope

| Kind          | Files                                                                                       | Read by                                      |
| ------------- | ------------------------------------------------------------------------------------------- | -------------------------------------------- |
| Instructions  | `AGENTS.md` and every nested `AGENTS.md`                                                    | Claude Code, the root in every session       |
| Skills        | `.claude/skills/*/` with their references                                                   | Claude Code on the workstation               |
| Kritika skill | `.agents/skills/*/`                                                                         | kritika, whole on every step of every review |
| Enforcement   | `.claude/settings.json`, `.lefthook.toml` and its remote configuration, `.kritika.yaml`     | Claude Code, lefthook and kritika            |
| Evidence      | `.justfile`, `*.just`, `.mise/config.toml`, `.github/workflows/`, `.gitignore` and the tree | the review                                   |

`.lefthook.toml` loads `lefthook.common.toml` from `home-operations/.github`, which lefthook
downloads to `.git/info/lefthook-remotes/`. The review reads that copy and never edits it.

## Steps

### 1. Inventory and Size

```bash
c=$(git rev-parse origin/main)
git ls-tree -r --name-only "$c" | grep -E '(^|/)(AGENTS|SKILL)\.md$|^\.claude/skills/' \
  | while read -r f; do printf '%5s %6s %s\n' "$(git show "$c:$f" | wc -l)" \
  "$(git show "$c:$f" | wc -c)" "$f"; done
```

- The root `AGENTS.md` stays at 200 lines or fewer, because every session loads it whole. A skill
  stays under 500 lines.
- `.agents/skills/kritika-pr-review/SKILL.md` is part of the prompt of every step of every kritika
  review, so each line there costs on every review. Its content covers only what kritika needs and
  its tools allow: `gh`, `curl`, `jq`, `grep`, `find`, `fetch_oci` and `fetch_repo`, without the
  cluster, `kubectl` or `flate`.
- The list of nested `AGENTS.md` files in the root matches the files in the tree.

### 2. Mechanical Checks

Paths in backticks that look like paths of this repository but do not exist, relative to the root,
to the directory of the file or to `kubernetes/apps/`. A path that `.gitignore` covers, such as
`kubernetes/kubeconfig`, is expected:

```bash
has() { git cat-file -e "$c:$1" 2>/dev/null; }
git ls-tree -r --name-only "$c" | grep -E '(^|/)(AGENTS|SKILL)\.md$' | while read -r f; do
  d=$(dirname "$f")
  git show "$c:$f" | grep -o '`[^` ]*/[^` ]*`' | tr -d '`' | grep -v -E '[<>*{}$:@]|^\.\./' \
    | sort -u | while read -r p; do
      q=${p%/}; t=${q%%/*}
      if has "$q" || has "$d/$q" || has "kubernetes/apps/$q" || git check-ignore -q "$p"; then
        continue
      fi
      if has "$t" || has "$d/$t"; then echo "$f: $p"; fi
    done
done
```

Then, each from `main`:

- Every `just` recipe that an instruction names appears in `just --list --list-submodules`, or as a
  `[private]` recipe in `.justfile` or a `*.just` file.
- Every tool in the Validation table of the root `AGENTS.md` resolves with `command -v <tool>`,
  where mise provides `flate` and `oxfmt` and the system the others.
- Each version that Managed Files lists appears in exactly those files, with one value:
  `git grep -n -E '<version pattern>' "$c"`.
- Each skill has frontmatter with a `name` that matches its folder and a `description`, and each
  skill that `.kritika.yaml` names under `skills.scope` exists under `skills.paths`.
- Each path that the root `AGENTS.md` puts under confirmation has a matching `ask` or `deny` rule
  in `.claude/settings.json`, and each `ask` or `deny` rule matches a rule in an `AGENTS.md`.
- A workaround that cites an upstream issue, such as `cilium/cilium#<n>`, is checked with
  `gh issue view <n> -R <repo> --json state,closedAt`. A closed issue makes it a candidate for
  removal once the fixed release runs here.

### 3. Review

| Check                                 | What it means here                                                                                                                                     |
| ------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Commands that no longer exist         | A `just` recipe, script, tool, flag or `kubectl` resource that `main` or the cluster no longer has.                                                    |
| Outdated architecture                 | Namespaces, applications, components, Flux sources, storage or hosts that moved or went away, checked against the tree and a read-only command.        |
| Contradictory instructions            | Two files or two sections that require different things, including a skill against an `AGENTS.md` and `docs/` against a manifest.                      |
| Rules already enforced by tooling     | A rule that lefthook, `.claude/settings.json` or CI enforces. It shrinks to one line when the agent needs it to plan, so that it does not hit a block. |
| Vague instructions                    | A rule without a concrete path, command, value or condition, so that two agents would act differently.                                                 |
| Repeated content                      | The same rule in two places. It stays in the narrowest file that covers every case, and the others point there.                                        |
| Temporary task requirements           | A rule for one migration, workaround or date that is over, or that belongs in `docs/` or nowhere.                                                      |
| Missing security boundaries           | A path or action with the effect of those in Security Boundaries, such as a new privileged workload or public route, that no rule covers.              |
| Missing generated-file warnings       | A file that a tool writes, such as a lock file or a rendered configuration, that no rule keeps agents from editing or committing.                      |
| Missing verification commands         | A kind of change without a check in the Validation table, or a check that the table names but that does not run.                                       |
| Wrong scope                           | A rule for one tree in the root, or a repository-wide rule in a nested file.                                                                           |
| Content for a nested `AGENTS.md`      | Rules in the root that apply to one tree only, which move to that tree to save root lines.                                                             |
| Procedures for a skill                | A multi-step procedure that only some tasks need, which costs root lines in every session.                                                             |
| Rules that need technical enforcement | A boundary that only text protects, which an `ask` or `deny` rule, a lefthook job or a CI check could enforce.                                         |

A rule that looks wrong or unused gets `git log -S '<phrase>' -- <file>` and `git blame` before the
review proposes its removal, because the reason can be in the commit.

## Report

Each finding gets this entry. The findings are ordered by severity.

```markdown
### <n>. <short title>

- **Severity:** <High | Medium | Low>
- **Current instruction:** `<file>:<line>`: <quote or summary>
- **Repository evidence:** <command and what it showed>
- **Recommended correction:** <the new text, or the removal>
- **Recommended destination:** <file, nested AGENTS.md, skill, docs/, tooling or removal>
```

- **High:** the instruction leads an agent to a harmful, failing or unconfirmed action, such as a
  missing or contradicted boundary, a wrong command against the cluster or a wrong list of version
  files.
- **Medium:** the instruction is outdated or vague, so that it wastes steps or produces wrong work.
- **Low:** repetition, wording, size or scope that only costs tokens.

The report ends with these sections, each a short list with the finding numbers:

1. Instructions to keep, by section.
2. Instructions to remove.
3. Instructions to rewrite.
4. Suggested nested files and skills.
5. Rules for tooling, with the `ask` or `deny` rule, lefthook job or CI check.
6. Proposed revised outline of the root `AGENTS.md`, only when the findings change its structure.

## After Approval

- The changes are made in a clone of `main` in the scratchpad, so that the working tree of the
  owner stays untouched, and follow the Writing Style of the root `AGENTS.md`.
- The checks of the Validation table run on the changed files, and steps 1 and 2 run again on the
  clone.
- The owner gets one patch and one commit message per concern, and fish commands with absolute
  paths that apply, commit and push it. The Git rules of the root `AGENTS.md` decide whether the
  commit goes directly to `main`.
- The completion report of the root `AGENTS.md` ends the task.
